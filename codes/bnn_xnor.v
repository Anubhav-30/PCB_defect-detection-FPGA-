// Binary XNOR/popcount inspection layer.
//  1) pass 1: mean brightness of the frame
//  2) pass 2: binarize each pixel (pix > mean), XNOR with golden-template bit,
//     popcount mismatches overall and per 16x15-pixel block (10 x 8 grid)
//  enroll=1 -> the binarized frame is stored as the new golden template instead.
module bnn_xnor #(parameter [7:0] BLK_THR = 8'd70, parameter [14:0] TOT_THR = 15'd2500) (
    input  wire clk, rst, start, enroll,
    output reg  [14:0] rd_addr,
    input  wire [7:0]  pix,
    input  wire        t_bit,
    output reg  t_we,
    output reg  [14:0] t_waddr,
    output reg  t_wdata,
    output reg  done,
    output reg  [1:0] status,          // 0 OK, 1 DEFECT, 2 REF SET, 3 NO REF
    output reg  [3:0] worst_bx,        // 0..9
    output reg  [2:0] worst_by,        // 0..7
    output reg  [14:0] tot_mm
);
    localparam [3:0] A_IDLE=0, P1_ADDR=1, P1_WAIT=2, P1_USE=3, A_MEAN=4,
                     P2_ADDR=5, P2_WAIT=6, P2_USE=7, A_BAND=8, A_FIN=9;
    localparam [14:0] NPIX = 15'd19200;

    reg [3:0]  st;
    reg [14:0] ptr;
    reg [22:0] sum;
    reg [7:0]  mean;
    reg [7:0]  x;
    reg [3:0]  rib, bi;
    reg [2:0]  band;
    reg [7:0]  cnt [0:9];
    reg [7:0]  worst_cnt;
    reg        enr, ref_valid;
    integer    k;

    wire [24:0] prod = sum[22:8] * 10'd874;      // ~ sum/19200
    wire        b    = (pix > mean);
    wire        mism = b ^ t_bit;

    always @(posedge clk) begin
        done <= 1'b0; t_we <= 1'b0;
        if (rst) begin
            st <= A_IDLE; ref_valid <= 1'b0; status <= 2'd3;
        end else case (st)
            A_IDLE: if (start) begin enr <= enroll; ptr <= 15'd0; sum <= 23'd0; st <= P1_ADDR; end
            P1_ADDR: begin rd_addr <= ptr; st <= P1_WAIT; end
            P1_WAIT: st <= P1_USE;
            P1_USE: begin
                sum <= sum + pix;
                if (ptr == NPIX-1) st <= A_MEAN;
                else begin ptr <= ptr + 15'd1; st <= P1_ADDR; end
            end
            A_MEAN: begin
                mean <= prod[23:16];
                ptr <= 15'd0; x <= 8'd0; rib <= 4'd0; band <= 3'd0; bi <= 4'd0;
                tot_mm <= 15'd0; worst_cnt <= 8'd0; worst_bx <= 4'd0; worst_by <= 3'd0;
                for (k = 0; k < 10; k = k + 1) cnt[k] <= 8'd0;
                st <= P2_ADDR;
            end
            P2_ADDR: begin rd_addr <= ptr; st <= P2_WAIT; end
            P2_WAIT: st <= P2_USE;
            P2_USE: begin
                if (enr) begin t_we <= 1'b1; t_waddr <= ptr; t_wdata <= b; end
                else if (mism) begin
                    tot_mm <= tot_mm + 15'd1;
                    cnt[x[7:4]] <= cnt[x[7:4]] + 8'd1;
                end
                if (x == 8'd159) begin
                    x <= 8'd0;
                    if (rib == 4'd14) begin rib <= 4'd0; bi <= 4'd0; st <= A_BAND; end
                    else begin rib <= rib + 4'd1; ptr <= ptr + 15'd1; st <= P2_ADDR; end
                end else begin
                    x <= x + 8'd1; ptr <= ptr + 15'd1; st <= P2_ADDR;
                end
            end
            A_BAND: begin
                if (cnt[bi] > worst_cnt) begin
                    worst_cnt <= cnt[bi]; worst_bx <= bi; worst_by <= band;
                end
                cnt[bi] <= 8'd0;
                if (bi == 4'd9) begin
                    if (band == 3'd7) st <= A_FIN;
                    else begin band <= band + 3'd1; ptr <= ptr + 15'd1; st <= P2_ADDR; end
                end else bi <= bi + 4'd1;
            end
            A_FIN: begin
                done <= 1'b1;
                if (enr) begin ref_valid <= 1'b1; status <= 2'd2; end
                else if (!ref_valid) status <= 2'd3;
                else if (worst_cnt >= BLK_THR || tot_mm >= TOT_THR) status <= 2'd1;
                else status <= 2'd0;
                st <= A_IDLE;
            end
            default: st <= A_IDLE;
        endcase
    end
endmodule
