// microSD in SPI mode, raw sector writes (no filesystem).
// start -> writes NSEC sectors starting at sector0 with the 160x120 frame (19200 bytes, zero padded)
module sd_raw_writer #(parameter NSEC = 38, parameter [14:0] NBYTES = 15'd19200) (
    input  wire clk, rst, start,
    input  wire [31:0] sector0,
    output reg  [14:0] rd_addr,
    input  wire [7:0]  rd_data,
    output reg  busy, done, ready, err_p,
    output reg  [7:0] err_code,
    output wire sclk, mosi,
    input  wire miso,
    output reg  cs
);
    localparam [5:0]
      S_POR=0, S_DUMMY=1, S_TX=2, S_TXW=3, S_CMD=4, S_R1=5, S_R1C=6, S_EXTRA=7, S_EXTRAC=8,
      S_CMDDONE=9, S_I_CMD0=10, S_I_CMD0C=11, S_I_CMD8=12, S_I_CMD8C=13, S_I_ACMD=14,
      S_I_ACMD41=15, S_I_ACMD41C=16, S_I_CMD58=17, S_I_CMD58C=18, S_IDLE=19,
      S_W_CMD=20, S_W_CMDC=21, S_W_TOK=23, S_W_ADDR=24, S_W_WT=25, S_W_LD=26, S_W_NXT=27,
      S_W_C1=28, S_W_C2=29, S_W_DR=30, S_W_DRC=31, S_W_BUSY=32, S_W_BUSYC=33,
      S_W_NSEC=34, S_W_FIN=35, S_ERR=36;

    reg spi_start; reg [7:0] txb; reg fast;
    wire spi_busy; wire [7:0] spi_rx;
    spi_byte u_spi(.clk(clk), .rst(rst), .start(spi_start), .tx(txb), .fast(fast),
                   .rx(spi_rx), .busy(spi_busy), .sclk(sclk), .mosi(mosi), .miso(miso));

    reg [5:0] st, ret, aft;
    reg [5:0] cmd; reg [31:0] arg; reg [7:0] crc; reg extra, keep_cs;
    reg [2:0] cb; reg [4:0] poll; reg [1:0] xc; reg [31:0] ocr; reg [7:0] r1, rxb;
    reg [18:0] pcnt; reg [3:0] dcnt; reg [7:0] retries; reg [12:0] tries;
    reg sdhc, errd;
    reg [5:0] sec; reg [8:0] bi; reg [20:0] bz;
    wire [14:0] off = {sec[5:0], 9'b0} + {6'b0, bi};

    always @(posedge clk) begin
        spi_start <= 1'b0; done <= 1'b0; err_p <= 1'b0;
        if (rst) begin
            st <= S_POR; cs <= 1'b1; fast <= 1'b0; ready <= 1'b0; busy <= 1'b0;
            pcnt <= 19'd0; dcnt <= 4'd0; retries <= 8'd0; tries <= 13'd0; sdhc <= 1'b0;
            cb <= 3'd0; errd <= 1'b0; err_code <= 8'd0;
        end else case (st)
            S_POR: begin cs <= 1'b1; pcnt <= pcnt + 19'd1;
                         if (pcnt == 19'd400000) begin dcnt <= 4'd0; st <= S_DUMMY; end end
            S_DUMMY: begin cs <= 1'b1;
                if (dcnt == 4'd10) st <= S_I_CMD0;
                else begin dcnt <= dcnt + 4'd1; txb <= 8'hFF; ret <= S_DUMMY; st <= S_TX; end
            end
            S_TX:  begin spi_start <= 1'b1; st <= S_TXW; end
            S_TXW: if (!spi_busy && !spi_start) begin rxb <= spi_rx; st <= ret; end

            S_CMD: begin
                case (cb)
                    3'd0: txb <= {2'b01, cmd};
                    3'd1: txb <= arg[31:24];
                    3'd2: txb <= arg[23:16];
                    3'd3: txb <= arg[15:8];
                    3'd4: txb <= arg[7:0];
                    default: txb <= crc;
                endcase
                if (cb == 3'd5) begin cb <= 3'd0; ret <= S_R1; poll <= 5'd0; end
                else begin cb <= cb + 3'd1; ret <= S_CMD; end
                st <= S_TX;
            end
            S_R1:  begin txb <= 8'hFF; ret <= S_R1C; st <= S_TX; end
            S_R1C: begin
                if (!rxb[7]) begin r1 <= rxb; xc <= 2'd0; st <= extra ? S_EXTRA : S_CMDDONE; end
                else if (poll == 5'd20) begin r1 <= 8'hFF; st <= S_CMDDONE; end
                else begin poll <= poll + 5'd1; st <= S_R1; end
            end
            S_EXTRA:  begin txb <= 8'hFF; ret <= S_EXTRAC; st <= S_TX; end
            S_EXTRAC: begin ocr <= {ocr[23:0], rxb}; xc <= xc + 2'd1;
                            st <= (xc == 2'd3) ? S_CMDDONE : S_EXTRA; end
            S_CMDDONE: begin
                if (keep_cs) st <= aft;
                else begin cs <= 1'b1; txb <= 8'hFF; ret <= aft; st <= S_TX; end
            end

            // ---------------- init ----------------
            S_I_CMD0: begin cmd<=6'd0; arg<=32'd0; crc<=8'h95; extra<=1'b0; keep_cs<=1'b0;
                            aft<=S_I_CMD0C; cs<=1'b0; cb<=3'd0; st<=S_CMD; end
            S_I_CMD0C: if (r1 == 8'h01) st <= S_I_CMD8;
                       else if (retries == 8'd200) begin err_code <= 8'h0B; st <= S_ERR; end
                       else begin retries <= retries + 8'd1; st <= S_I_CMD0; end
            S_I_CMD8: begin cmd<=6'd8; arg<=32'h000001AA; crc<=8'h87; extra<=1'b1; keep_cs<=1'b0;
                            aft<=S_I_CMD8C; cs<=1'b0; cb<=3'd0; st<=S_CMD; end
            S_I_CMD8C: if (r1 == 8'h01 && ocr[7:0] == 8'hAA) begin tries <= 13'd0; st <= S_I_ACMD; end
                       else begin err_code <= 8'h0D; st <= S_ERR; end
            S_I_ACMD: begin cmd<=6'd55; arg<=32'd0; crc<=8'h65; extra<=1'b0; keep_cs<=1'b0;
                            aft<=S_I_ACMD41; cs<=1'b0; cb<=3'd0; st<=S_CMD; end
            S_I_ACMD41: begin cmd<=6'd41; arg<=32'h40000000; crc<=8'h77; extra<=1'b0; keep_cs<=1'b0;
                            aft<=S_I_ACMD41C; cs<=1'b0; cb<=3'd0; st<=S_CMD; end
            S_I_ACMD41C: if (r1 == 8'h00) st <= S_I_CMD58;
                         else if (tries == 13'd6000) begin err_code <= 8'h10; st <= S_ERR; end
                         else begin tries <= tries + 13'd1; st <= S_I_ACMD; end
            S_I_CMD58: begin cmd<=6'd58; arg<=32'd0; crc<=8'h01; extra<=1'b1; keep_cs<=1'b0;
                            aft<=S_I_CMD58C; cs<=1'b0; cb<=3'd0; st<=S_CMD; end
            S_I_CMD58C: if (r1 == 8'h00) begin sdhc <= ocr[30]; fast <= 1'b1; ready <= 1'b1; st <= S_IDLE; end
                        else begin err_code <= 8'h12; st <= S_ERR; end

            // ---------------- write image ----------------
            S_IDLE: begin busy <= 1'b0; cs <= 1'b1;
                          if (start) begin busy <= 1'b1; sec <= 6'd0; st <= S_W_CMD; end end
            S_W_CMD: begin cmd<=6'd24;
                           arg <= sdhc ? (sector0 + {26'd0, sec}) : ((sector0 + {26'd0, sec}) << 9);
                           crc<=8'h01; extra<=1'b0; keep_cs<=1'b1; aft<=S_W_CMDC; cs<=1'b0; cb<=3'd0; st<=S_CMD; end
            S_W_CMDC: if (r1 == 8'h00) begin txb <= 8'hFF; ret <= S_W_TOK; st <= S_TX; end
                      else begin err_code <= 8'h20; st <= S_ERR; end
            S_W_TOK:  begin txb <= 8'hFE; bi <= 9'd0; ret <= S_W_ADDR; st <= S_TX; end
            S_W_ADDR: begin rd_addr <= off; st <= S_W_WT; end
            S_W_WT:   st <= S_W_LD;
            S_W_LD:   begin txb <= (off < NBYTES) ? rd_data : 8'h00; ret <= S_W_NXT; st <= S_TX; end
            S_W_NXT:  if (bi == 9'd511) st <= S_W_C1; else begin bi <= bi + 9'd1; st <= S_W_ADDR; end
            S_W_C1:   begin txb <= 8'hFF; ret <= S_W_C2; st <= S_TX; end
            S_W_C2:   begin txb <= 8'hFF; ret <= S_W_DR; st <= S_TX; end
            S_W_DR:   begin txb <= 8'hFF; ret <= S_W_DRC; st <= S_TX; end
            S_W_DRC:  if ((rxb & 8'h1F) == 8'h05) begin bz <= 21'd0; st <= S_W_BUSY; end
                      else begin err_code <= 8'h21; st <= S_ERR; end
            S_W_BUSY: begin txb <= 8'hFF; ret <= S_W_BUSYC; st <= S_TX; end
            S_W_BUSYC: if (rxb == 8'hFF) st <= S_W_NSEC;
                       else if (bz == 21'd1500000) begin err_code <= 8'h22; st <= S_ERR; end
                       else begin bz <= bz + 21'd1; st <= S_W_BUSY; end
            S_W_NSEC: begin cs <= 1'b1; txb <= 8'hFF; sec <= sec + 6'd1;
                            ret <= (sec == NSEC-1) ? S_W_FIN : S_W_CMD; st <= S_TX; end
            S_W_FIN:  begin done <= 1'b1; busy <= 1'b0; st <= S_IDLE; end
            S_ERR: begin busy <= 1'b0; cs <= 1'b1;
                if (ready) begin err_p <= 1'b1; st <= S_IDLE; end
                else if (!errd) begin err_p <= 1'b1; errd <= 1'b1; end
            end
            default: st <= S_ERR;
        endcase
    end
endmodule
