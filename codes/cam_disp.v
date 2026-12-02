// Continuous camera -> display-RAM writer (independent of the one-shot cam_capture used by the BNN/SD path).
// Keeps Y of every 2nd pixel / 2nd line (320x240 half-res) and crops a centred 256 x IMG_H window,
// stored as 4-bit gray. With HDMI scaling x2 the window appears 1:1 with camera pixel positions.
// Uses the same PCLK oversampling scheme as cam_capture (everything in the 27 MHz domain).
module cam_disp #(parameter Y_ODD = 0, parameter IMG_H = 192) (
    input  wire clk, rst,
    input  wire pclk_i, vsync_i, href_i,
    input  wire [7:0] d_i,
    output reg  we,
    output reg  [15:0] waddr,
    output reg  [3:0]  wdata
);
    localparam [7:0] CY0 = (240 - IMG_H) / 2;     // first kept half-res row
    localparam [7:0] CY1 = CY0 + IMG_H;           // one past the last

    reg [2:0] pc; reg [1:0] vs, hr; reg [7:0] d1, d2;
    always @(posedge clk) begin
        pc <= {pc[1:0], pclk_i};
        vs <= {vs[0], vsync_i};
        hr <= {hr[0], href_i};
        d1 <= d_i; d2 <= d1;
    end
    wire pix_en = pc[1] & ~pc[2];

    reg vs_q, hr_q;
    reg [10:0] colb;
    reg [8:0]  row;
    wire [9:0] x    = colb[10:1];
    wire       is_y = (colb[0] == (Y_ODD != 0));
    wire [8:0] cx   = x[9:1];                     // half-res column 0..319
    wire [7:0] cy   = row[8:1];                   // half-res row    0..239
    wire       x_ok = ~x[0]   && (cx >= 9'd32) && (cx < 9'd288);
    wire       y_ok = ~row[0] && (cy >= CY0)   && (cy < CY1);
    wire [8:0] dxf  = cx - 9'd32;
    wire [7:0] dx   = dxf[7:0];
    wire [7:0] dy   = cy - CY0;

    always @(posedge clk) begin
        we <= 1'b0;
        if (rst) begin
            vs_q <= 1'b0; hr_q <= 1'b0; colb <= 11'd0; row <= 9'd0;
        end else if (pix_en) begin
            vs_q <= vs[1]; hr_q <= hr[1];
            if (vs[1] && !vs_q) begin             // VSYNC rising = new frame
                row <= 9'd0; colb <= 11'd0;
            end else begin
                if (hr[1]) begin
                    colb <= colb + 11'd1;
                    if (is_y && x_ok && y_ok) begin
                        we <= 1'b1; waddr <= {dy, dx}; wdata <= d2[7:4];
                    end
                end
                if (!hr[1] && hr_q) begin row <= row + 9'd1; colb <= 11'd0; end
            end
        end
    end
endmodule
