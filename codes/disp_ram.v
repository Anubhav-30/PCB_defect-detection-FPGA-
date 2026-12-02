// Display frame buffer: 256 x IMG_H pixels, 4-bit gray.
// Built from NBANK = IMG_H/16 explicit banks of 4096x4 (= one Tang Nano 9K BSRAM each),
// so the block-RAM cost is exactly NBANK blocks (12 for IMG_H=192).
// Written in the 27 MHz camera domain, read in the HDMI pixel-clock domain.
// Address = {row[7:0], col[7:0]}; bank = row[7:4].
module disp_ram #(parameter IMG_H = 192) (
    input  wire        wclk, we,
    input  wire [15:0] waddr,
    input  wire [3:0]  wdata,
    input  wire        rclk,
    input  wire [15:0] raddr,
    output wire [3:0]  rdata
);
    localparam NBANK = IMG_H / 16;
    wire [4*NBANK-1:0] qv;
    reg  [3:0] bank_q;

    genvar b;
    generate
        for (b = 0; b < NBANK; b = b + 1) begin : bk
            reg [3:0] mem [0:4095];
            reg [3:0] rd;
            always @(posedge wclk) if (we && waddr[15:12] == b) mem[waddr[11:0]] <= wdata;
            always @(posedge rclk) rd <= mem[raddr[11:0]];
            assign qv[4*b +: 4] = rd;
        end
    endgenerate

    always @(posedge rclk) bank_q <= raddr[15:12];
    assign rdata = (bank_q < NBANK) ? qv[4*bank_q +: 4] : 4'd0;
endmodule
