// Captures ONE frame on request, keeps Y (brightness) of every 4th pixel / 4th line
// -> 160x120 gray image, address = row*160 + col. Everything runs in the 27 MHz domain
// (PCLK is only 6.75 MHz, so it is oversampled instead of used as a clock).
module cam_capture #(parameter Y_ODD = 0) (
    input  wire clk, rst, arm,
    input  wire pclk_i, vsync_i, href_i,
    input  wire [7:0] d_i,
    output reg  we,
    output reg  [14:0] waddr,
    output reg  [7:0]  wdata,
    output reg  frame_done,
    output wire busy
);
    reg [2:0] pc; reg [1:0] vs, hr; reg [7:0] d1, d2;
    always @(posedge clk) begin
        pc <= {pc[1:0], pclk_i};
        vs <= {vs[0], vsync_i};
        hr <= {hr[0], href_i};
        d1 <= d_i; d2 <= d1;
    end
    wire pix_en = pc[1] & ~pc[2];

    reg vs_q, hr_q, armed, capturing;
    reg [10:0] colb;
    reg [8:0]  row;
    wire [9:0] x     = colb[10:1];
    wire       is_y  = (colb[0] == (Y_ODD != 0));
    wire       x_ok  = (x[1:0] == 2'b00) && (x < 10'd640);
    wire       r_ok  = (row[1:0] == 2'b00) && (row[8:2] < 7'd120);
    wire [7:0] col   = x[9:2];
    wire [6:0] r     = row[8:2];
    wire [14:0] addr = ({8'd0, r} << 7) + ({8'd0, r} << 5) + {7'd0, col};

    always @(posedge clk) begin
        we <= 1'b0; frame_done <= 1'b0;
        if (rst) begin
            armed <= 1'b0; capturing <= 1'b0; vs_q <= 1'b0; hr_q <= 1'b0;
            colb <= 11'd0; row <= 9'd0;
        end else begin
            if (arm) armed <= 1'b1;
            if (pix_en) begin
                vs_q <= vs[1]; hr_q <= hr[1];
                if (vs[1] && !vs_q) begin               // VSYNC rising = frame boundary
                    row <= 9'd0; colb <= 11'd0;
                    if (capturing) begin capturing <= 1'b0; frame_done <= 1'b1; end
                    else if (armed) begin capturing <= 1'b1; armed <= 1'b0; end
                end else begin
                    if (hr[1]) begin
                        colb <= colb + 11'd1;
                        if (capturing && is_y && x_ok && r_ok) begin
                            we <= 1'b1; waddr <= addr; wdata <= d2;
                        end
                    end
                    if (!hr[1] && hr_q) begin row <= row + 9'd1; colb <= 11'd0; end
                end
            end
        end
    end
    assign busy = armed | capturing;
endmodule
