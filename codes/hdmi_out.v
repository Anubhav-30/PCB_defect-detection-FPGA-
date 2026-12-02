// Gowin GW1NR-9 (Tang Nano 9K) HDMI/DVI transmitter wrapper (emulated-LVDS outputs, 3.3 V bank).
// 27 MHz -> rPLL 126 MHz (FCLK) -> CLKDIV/5 = 25.2 MHz (pixel clock) -> OSER10 (10:1 DDR) -> ELVDS_OBUF.
module hdmi_out #(
    parameter IMG_H = 192,
    parameter [9:0] CLK_PATTERN = 10'b1111100000     // if the monitor will not lock, try 10'b0000011111
) (
    input  wire        clk27,
    input  wire [1:0]  status,
    input  wire [3:0]  worst_bx,
    input  wire [2:0]  worst_by,
    output wire        pix_clk,                      // read clock for the display RAM
    output wire [15:0] ram_raddr,
    input  wire [3:0]  ram_q,
    output wire        tmds_clk_p, tmds_clk_n,
    output wire [2:0]  tmds_d_p, tmds_d_n
);
    wire fclk, lock;

    rPLL #(
        .FCLKIN("27"), .DEVICE("GW1NR-9C"),
        .IDIV_SEL(2), .FBDIV_SEL(13), .ODIV_SEL(4),      // 27*14/3 = 126 MHz, VCO = 504 MHz
        .DYN_IDIV_SEL("false"), .DYN_FBDIV_SEL("false"), .DYN_ODIV_SEL("false"),
        .PSDA_SEL("0000"), .DYN_DA_EN("false"), .DUTYDA_SEL("1000"),
        .CLKOUT_FT_DIR(1'b1), .CLKOUTP_FT_DIR(1'b1),
        .CLKOUT_DLY_STEP(0), .CLKOUTP_DLY_STEP(0),
        .CLKFB_SEL("internal"),
        .CLKOUT_BYPASS("false"), .CLKOUTP_BYPASS("false"), .CLKOUTD_BYPASS("false"),
        .DYN_SDIV_SEL(2), .CLKOUTD_SRC("CLKOUT"), .CLKOUTD3_SRC("CLKOUT")
    ) u_pll (
        .CLKOUT(fclk), .LOCK(lock), .CLKOUTP(), .CLKOUTD(), .CLKOUTD3(),
        .RESET(1'b0), .RESET_P(1'b0), .CLKIN(clk27), .CLKFB(1'b0),
        .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0), .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0)
    );

    CLKDIV #(.DIV_MODE("5"), .GSREN("false")) u_div (
        .CLKOUT(pix_clk), .HCLKIN(fclk), .RESETN(lock), .CALIB(1'b0)
    );

    // reset for the pixel domain: asserts immediately, releases synchronously
    reg [2:0] rs;
    always @(posedge pix_clk or negedge lock)
        if (!lock) rs <= 3'b000; else rs <= {rs[1:0], 1'b1};
    wire rst_pix = ~rs[2];

    wire [9:0] tb, tg, tr;
    hdmi_core #(.IMG_H(IMG_H)) u_core (
        .pix_clk(pix_clk), .rst(rst_pix),
        .status_a(status), .bx_a(worst_bx), .by_a(worst_by),
        .ram_raddr(ram_raddr), .ram_q(ram_q),
        .tmds_b(tb), .tmds_g(tg), .tmds_r(tr));

    wire sb, sg, sr, sc;
    OSER10 u_os_b (.Q(sb), .D0(tb[0]), .D1(tb[1]), .D2(tb[2]), .D3(tb[3]), .D4(tb[4]),
                   .D5(tb[5]), .D6(tb[6]), .D7(tb[7]), .D8(tb[8]), .D9(tb[9]),
                   .PCLK(pix_clk), .FCLK(fclk), .RESET(~lock));
    OSER10 u_os_g (.Q(sg), .D0(tg[0]), .D1(tg[1]), .D2(tg[2]), .D3(tg[3]), .D4(tg[4]),
                   .D5(tg[5]), .D6(tg[6]), .D7(tg[7]), .D8(tg[8]), .D9(tg[9]),
                   .PCLK(pix_clk), .FCLK(fclk), .RESET(~lock));
    OSER10 u_os_r (.Q(sr), .D0(tr[0]), .D1(tr[1]), .D2(tr[2]), .D3(tr[3]), .D4(tr[4]),
                   .D5(tr[5]), .D6(tr[6]), .D7(tr[7]), .D8(tr[8]), .D9(tr[9]),
                   .PCLK(pix_clk), .FCLK(fclk), .RESET(~lock));
    OSER10 u_os_c (.Q(sc), .D0(CLK_PATTERN[0]), .D1(CLK_PATTERN[1]), .D2(CLK_PATTERN[2]), .D3(CLK_PATTERN[3]),
                   .D4(CLK_PATTERN[4]), .D5(CLK_PATTERN[5]), .D6(CLK_PATTERN[6]), .D7(CLK_PATTERN[7]),
                   .D8(CLK_PATTERN[8]), .D9(CLK_PATTERN[9]),
                   .PCLK(pix_clk), .FCLK(fclk), .RESET(~lock));

    ELVDS_OBUF u_ob_b (.I(sb), .O(tmds_d_p[0]), .OB(tmds_d_n[0]));   // data0 = blue
    ELVDS_OBUF u_ob_g (.I(sg), .O(tmds_d_p[1]), .OB(tmds_d_n[1]));   // data1 = green
    ELVDS_OBUF u_ob_r (.I(sr), .O(tmds_d_p[2]), .OB(tmds_d_n[2]));   // data2 = red
    ELVDS_OBUF u_ob_c (.I(sc), .O(tmds_clk_p),  .OB(tmds_clk_n));
endmodule

