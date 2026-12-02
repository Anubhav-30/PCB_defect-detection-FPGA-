// 640x480@60 DVI video generator + overlay + TMDS encoding (pure RTL, runs on pix_clk ~25.2 MHz).
//  - 256 x IMG_H gray window from the display RAM, shown x2 and centred (512 x 2*IMG_H).
//    Display pixel (h,v) lines up with camera pixel (h,v) -> block grid maps 1:1.
//  - Border colour = inspection status (green OK, red DEFECT, blue REF SET, grey NO REF).
//  - On DEFECT a yellow box is drawn around the worst 64x60 block (worst_bx/worst_by).
module hdmi_core #(parameter IMG_H = 192) (
    input  wire        pix_clk,
    input  wire        rst,                 // synchronous to pix_clk
    input  wire [1:0]  status_a,            // from the 27 MHz domain (synchronised here)
    input  wire [3:0]  bx_a,
    input  wire [2:0]  by_a,
    output wire [15:0] ram_raddr,           // combinational from h/v; RAM read is registered
    input  wire [3:0]  ram_q,
    output wire [9:0]  tmds_b, tmds_g, tmds_r
);
    localparam [9:0] VOFF = 10'd240 - IMG_H;

    // ---- cross-domain sync of the (slowly changing) status ----
    reg [1:0] st_m, st_s; reg [3:0] bx_m, bx_s; reg [2:0] by_m, by_s;
    always @(posedge pix_clk) begin
        st_m <= status_a; st_s <= st_m;
        bx_m <= bx_a;     bx_s <= bx_m;
        by_m <= by_a;     by_s <= by_m;
    end

    // ---- 640x480@60 timing: 800 x 525 total, hsync/vsync active low ----
    reg [9:0] h, v;
    always @(posedge pix_clk) begin
        if (rst) begin h <= 10'd0; v <= 10'd0; end
        else if (h == 10'd799) begin
            h <= 10'd0;
            v <= (v == 10'd524) ? 10'd0 : v + 10'd1;
        end else h <= h + 10'd1;
    end
    wire de0 = (h < 10'd640) && (v < 10'd480);
    wire hs0 = ~((h >= 10'd656) && (h < 10'd752));
    wire vs0 = ~((v >= 10'd490) && (v < 10'd492));

    // ---- latch status once per frame ----
    reg [1:0] stat; reg [9:0] box_x0, box_y0;
    wire [9:0] by60 = {1'b0, by_s, 6'd0} - {5'd0, by_s, 2'd0};     // by*60
    always @(posedge pix_clk) if (h == 10'd0 && v == 10'd0) begin
        stat   <= st_s;
        box_x0 <= {bx_s, 6'd0};                                    // bx*64
        box_y0 <= by60;
    end

    // ---- image window / RAM address (stage 0) ----
    wire in_img = (h >= 10'd64) && (h < 10'd576) && (v >= VOFF) && (v < VOFF + 10'd2*IMG_H);
    wire [9:0] hx = h - 10'd64;
    wire [9:0] vy = v - VOFF;
    assign ram_raddr = in_img ? {vy[8:1], hx[8:1]} : 16'd0;

    // defect box: 3-px outline around [x0,x0+64) x [y0,y0+60)
    wire in_o = (h >= box_x0) && (h < box_x0 + 10'd64) && (v >= box_y0) && (v < box_y0 + 10'd60);
    wire in_i = (h >= box_x0 + 10'd3) && (h < box_x0 + 10'd61) && (v >= box_y0 + 10'd3) && (v < box_y0 + 10'd57);
    wire box0 = (stat == 2'd1) && in_o && !in_i;

    // ---- stage 1: align flags with the RAM read data ----
    reg de1, hs1, vs1, img1, box1;
    always @(posedge pix_clk) begin
        de1 <= de0; hs1 <= hs0; vs1 <= vs0; img1 <= in_img; box1 <= box0;
    end

    // ---- stage 2: pixel colour ----
    wire [7:0] gray = {ram_q, ram_q};
    reg [7:0] pr, pg, pb; reg de2, hs2, vs2;
    always @(posedge pix_clk) begin
        de2 <= de1; hs2 <= hs1; vs2 <= vs1;
        if (box1)      begin pr <= 8'hFF; pg <= 8'hE0; pb <= 8'h00; end
        else if (img1) begin pr <= gray;  pg <= gray;  pb <= gray;  end
        else case (stat)
            2'd0:    begin pr <= 8'h00; pg <= 8'hA0; pb <= 8'h00; end   // OK      -> green
            2'd1:    begin pr <= 8'hC0; pg <= 8'h00; pb <= 8'h00; end   // DEFECT  -> red
            2'd2:    begin pr <= 8'h00; pg <= 8'h40; pb <= 8'hD0; end   // REF SET -> blue
            default: begin pr <= 8'h50; pg <= 8'h50; pb <= 8'h50; end   // NO REF  -> grey
        endcase
    end

    // ---- stage 3: TMDS encode (blue carries hsync/vsync during blanking) ----
    tmds_encoder enc_b (.clk(pix_clk), .rst(rst), .data(pb), .c0(hs2),  .c1(vs2),  .de(de2), .q_out(tmds_b));
    tmds_encoder enc_g (.clk(pix_clk), .rst(rst), .data(pg), .c0(1'b0), .c1(1'b0), .de(de2), .q_out(tmds_g));
    tmds_encoder enc_r (.clk(pix_clk), .rst(rst), .data(pr), .c0(1'b0), .c1(1'b0), .de(de2), .q_out(tmds_r));
endmodule
