// Tang Nano 9K  --  OV7670 PCB inspector
//  S1/S2 buttons: set golden reference / save current frame to microSD
//  Results over UART (115200) and LEDs.
module top (
    input  wire clk27,
    input  wire btn_ref_n, btn_save_n,
    input  wire cam_pclk, cam_vsync, cam_href,
    input  wire [7:0] cam_d,
    output wire cam_xclk, cam_scl,
    inout  wire cam_sda,
    output wire sd_sclk, sd_mosi, sd_cs,
    input  wire sd_miso,
    output wire uart_tx,
    output wire [5:0] led_n,
    // HDMI (Tang Nano 9K on-board connector)
    output wire tmds_clk_p, tmds_clk_n,
    output wire [2:0] tmds_d_p, tmds_d_n
);
    // ------------ tunables ------------
    localparam [31:0] SAVE_BASE = 32'd1000000;  // first raw sector used for images (use a spare card!)
    localparam [7:0]  BLK_THR   = 8'd70;        // mismatching px in one 16x15 block (of 240) => DEFECT
    localparam [14:0] TOT_THR   = 15'd2500;     // total mismatching px (of 19200)       => DEFECT
    localparam        Y_ODD     = 0;            // set 1 if the picture looks like noise/colour garbage
    localparam        IMG_H     = 128;          // HDMI window height (multiple of 16): 192 -> 12 BSRAM, 128 -> 8 BSRAM

    // ------------ reset, camera clock ------------
    reg [15:0] por = 16'd0;
    wire rst = ~(&por);
    always @(posedge clk27) if (!(&por)) por <= por + 16'd1;

    reg xclk_r = 1'b0;
    always @(posedge clk27) xclk_r <= ~xclk_r;        // 13.5 MHz
    assign cam_xclk = xclk_r;

    // ------------ buttons ------------
    wire p_ref, p_save;
    btn_pulse b1 (.clk(clk27), .rst(rst), .btn_n(btn_ref_n),  .pulse(p_ref));
    btn_pulse b2 (.clk(clk27), .rst(rst), .btn_n(btn_save_n), .pulse(p_save));

    // ------------ camera init + capture ------------
    wire cam_done;
    ov7670_sccb_init u_init (.clk(clk27), .rst(rst), .scl(cam_scl), .sda(cam_sda), .done(cam_done));

    reg  cap_arm;
    wire cap_we, frame_done, cap_busy;
    wire [14:0] cap_waddr; wire [7:0] cap_wdata;
    cam_capture #(.Y_ODD(Y_ODD)) u_cap (
        .clk(clk27), .rst(rst), .arm(cap_arm),
        .pclk_i(cam_pclk), .vsync_i(cam_vsync), .href_i(cam_href), .d_i(cam_d),
        .we(cap_we), .waddr(cap_waddr), .wdata(cap_wdata),
        .frame_done(frame_done), .busy(cap_busy));

    // ------------ memories ------------
    localparam [3:0] T_BOOT=0, T_SETTLE=1, T_ARM=2, T_CAP=3, T_AN=4, T_ANW=5, T_SD=6, T_SDW=7;
    reg [3:0] st;
    wire [14:0] an_raddr, sd_raddr;
    wire sd_sel = (st == T_SD) || (st == T_SDW);
    wire [14:0] ram_raddr = sd_sel ? sd_raddr : an_raddr;
    wire [7:0] ram_q; wire t_q, t_we, t_wdata; wire [14:0] t_waddr;
    frame_ram u_ram (.clk(clk27), .we(cap_we), .waddr(cap_waddr), .wdata(cap_wdata),
                     .raddr(ram_raddr), .rdata(ram_q));
    tmpl_ram  u_tm  (.clk(clk27), .we(t_we), .waddr(t_waddr), .wdata(t_wdata),
                     .raddr(an_raddr), .rdata(t_q));

    // ------------ XNOR/popcount classifier ------------
    reg an_start, an_enroll;
    wire an_done; wire [1:0] an_status; wire [3:0] an_bx; wire [2:0] an_by; wire [14:0] an_tot;
    bnn_xnor #(.BLK_THR(BLK_THR), .TOT_THR(TOT_THR)) u_an (
        .clk(clk27), .rst(rst), .start(an_start), .enroll(an_enroll),
        .rd_addr(an_raddr), .pix(ram_q), .t_bit(t_q),
        .t_we(t_we), .t_waddr(t_waddr), .t_wdata(t_wdata),
        .done(an_done), .status(an_status), .worst_bx(an_bx), .worst_by(an_by), .tot_mm(an_tot));

    // ------------ SD ------------
    reg sd_start; reg [31:0] sd_sector0;
    wire sd_busy, sd_done, sd_ready, sd_err_p; wire [7:0] sd_err_code;
    sd_raw_writer u_sd (
        .clk(clk27), .rst(rst), .start(sd_start), .sector0(sd_sector0),
        .rd_addr(sd_raddr), .rd_data(ram_q),
        .busy(sd_busy), .done(sd_done), .ready(sd_ready), .err_p(sd_err_p), .err_code(sd_err_code),
        .sclk(sd_sclk), .mosi(sd_mosi), .miso(sd_miso), .cs(sd_cs));

    // ------------ UART messages ------------
    reg [2:0] p_sel; reg [7:0] p_code; reg [9:0] p_idx; reg pend, msg_send;
    reg ev_boot, ev_sdok, ev_err, ev_saved, ev_to, ev_res;
    reg [1:0] r_status = 2'd3; reg [3:0] r_bx; reg [2:0] r_by; reg [14:0] r_tot;
    reg [7:0] err_code_r; reg [9:0] saved_idx_r;
    wire msg_busy;
    uart_msg u_msg (.clk(clk27), .send(msg_send), .sel(p_sel), .status(r_status), .bx(r_bx), .by(r_by),
                    .tot(r_tot), .idx(p_idx), .code(p_code), .busy(msg_busy), .tx(uart_tx));

    always @(posedge clk27) begin
        msg_send <= 1'b0;
        if (rst) pend <= 1'b0;
        else if (pend && !msg_busy && !msg_send) begin msg_send <= 1'b1; pend <= 1'b0; end
        else if (!pend) begin
            if (ev_boot)       begin p_sel <= 3'd5; pend <= 1'b1; end
            else if (ev_sdok)  begin p_sel <= 3'd2; pend <= 1'b1; end
            else if (ev_err)   begin p_sel <= 3'd3; p_code <= err_code_r; pend <= 1'b1; end
            else if (ev_saved) begin p_sel <= 3'd1; p_idx <= saved_idx_r; pend <= 1'b1; end
            else if (ev_to)    begin p_sel <= 3'd4; pend <= 1'b1; end
            else if (ev_res)   begin p_sel <= 3'd0; pend <= 1'b1; end
        end
    end

    // ------------ main controller ------------
    reg enroll_req, save_req, boot_sent, sd_ready_q, led_err;
    reg [23:0] wcnt; reg [26:0] tmo; reg [22:0] rep_timer; reg [9:0] save_idx; reg [24:0] led_cnt;

    always @(posedge clk27) begin
        an_start <= 1'b0; sd_start <= 1'b0; cap_arm <= 1'b0;
        ev_boot <= 1'b0; ev_sdok <= 1'b0; ev_err <= 1'b0; ev_saved <= 1'b0; ev_to <= 1'b0; ev_res <= 1'b0;
        if (rst) begin
            st <= T_BOOT; enroll_req <= 1'b0; save_req <= 1'b0; boot_sent <= 1'b0; sd_ready_q <= 1'b0;
            led_err <= 1'b0; save_idx <= 10'd0; rep_timer <= 23'd0; led_cnt <= 25'd0; wcnt <= 24'd0; tmo <= 27'd0;
            r_bx <= 4'd0; r_by <= 3'd0; r_tot <= 15'd0;
        end else begin
            if (p_ref)  enroll_req <= 1'b1;
            if (p_save) save_req   <= 1'b1;
            if (rep_timer != 0) rep_timer <= rep_timer - 23'd1;
            if (led_cnt != 0)   led_cnt   <= led_cnt - 25'd1;
            sd_ready_q <= sd_ready;
            if (sd_ready && !sd_ready_q) ev_sdok <= 1'b1;
            if (sd_err_p) begin ev_err <= 1'b1; err_code_r <= sd_err_code; led_err <= 1'b1; end
            if (!boot_sent) begin ev_boot <= 1'b1; boot_sent <= 1'b1; end

            case (st)
                T_BOOT:   if (cam_done) begin wcnt <= 24'd0; st <= T_SETTLE; end
                T_SETTLE: begin wcnt <= wcnt + 24'd1; if (wcnt == 24'd8000000) st <= T_ARM; end  // ~0.3 s AEC settle
                T_ARM:    begin cap_arm <= 1'b1; tmo <= 27'd0; st <= T_CAP; end
                T_CAP: begin
                    tmo <= tmo + 27'd1;
                    if (frame_done) st <= T_AN;
                    else if (tmo[26]) begin ev_to <= 1'b1; led_err <= 1'b1; st <= T_ARM; end
                end
                T_AN:  begin an_start <= 1'b1; an_enroll <= enroll_req; enroll_req <= 1'b0; st <= T_ANW; end
                T_ANW: if (an_done) begin
                    r_status <= an_status; r_bx <= an_bx; r_by <= an_by; r_tot <= an_tot;
                    if (an_status != r_status || rep_timer == 0 || an_status == 2'd2) begin
                        ev_res <= 1'b1; rep_timer <= 23'd6750000;
                    end
                    if (save_req && sd_ready) st <= T_SD;
                    else begin
                        if (save_req) begin save_req <= 1'b0; ev_err <= 1'b1; err_code_r <= 8'hFF; led_err <= 1'b1; end
                        st <= T_ARM;
                    end
                end
                T_SD:  begin sd_start <= 1'b1; sd_sector0 <= SAVE_BASE + ({22'd0, save_idx} * 32'd40);
                             save_req <= 1'b0; st <= T_SDW; end
                T_SDW: if (sd_done) begin
                           ev_saved <= 1'b1; saved_idx_r <= save_idx; save_idx <= save_idx + 10'd1;
                           led_cnt <= 25'd13500000; st <= T_ARM;
                       end else if (sd_err_p) st <= T_ARM;
                default: st <= T_BOOT;
            endcase
        end
    end

    // ------------ HDMI live view ------------
    // continuous 256xIMG_H 4-bit capture (separate from the one-shot BNN/SD capture above)
    wire        d_we;  wire [15:0] d_waddr;  wire [3:0] d_wdata;
    cam_disp #(.Y_ODD(Y_ODD), .IMG_H(IMG_H)) u_cd (
        .clk(clk27), .rst(rst),
        .pclk_i(cam_pclk), .vsync_i(cam_vsync), .href_i(cam_href), .d_i(cam_d),
        .we(d_we), .waddr(d_waddr), .wdata(d_wdata));

    wire        pix_clk;  wire [15:0] h_raddr;  wire [3:0] h_q;
    disp_ram #(.IMG_H(IMG_H)) u_dram (
        .wclk(clk27), .we(d_we), .waddr(d_waddr), .wdata(d_wdata),
        .rclk(pix_clk), .raddr(h_raddr), .rdata(h_q));

    hdmi_out #(.IMG_H(IMG_H)) u_hdmi (
        .clk27(clk27), .status(r_status), .worst_bx(r_bx), .worst_by(r_by),
        .pix_clk(pix_clk), .ram_raddr(h_raddr), .ram_q(h_q),
        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n), .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n));

    // LEDs (active low): [0] camera init done  [1] SD ready  [2] last=OK  [3] last=DEFECT
    //                    [4] image saved (0.5 s) [5] error latched
    assign led_n = ~{led_err, (led_cnt != 0), (r_status == 2'd1), (r_status == 2'd0), sd_ready, cam_done};
endmodule
