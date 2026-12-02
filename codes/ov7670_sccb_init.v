// Writes a few OV7670 registers over SCCB (I2C-like, write only, ID 0x42)
// Result: VGA, YUV422 output, full range, PCLK = XCLK/2
module ov7670_sccb_init #(parameter TICK_DIV = 68) (   // 27MHz/68/4 ~ 99 kHz
    input  wire clk,
    input  wire rst,
    output reg  scl,
    inout  wire sda,
    output reg  done
);
    localparam NREG = 5;
    function [15:0] rom;
        input [2:0] i;
        begin
            case (i)
                3'd0: rom = 16'h1280;  // COM7: soft reset
                3'd1: rom = 16'h1101;  // CLKRC: PCLK = XCLK / 2
                3'd2: rom = 16'h1200;  // COM7: VGA, YUV
                3'd3: rom = 16'h3A04;  // TSLB: byte order
                3'd4: rom = 16'h40C0;  // COM15: full range 00-FF
                default: rom = 16'hFFFF;
            endcase
        end
    endfunction

    wire [15:0] rv;
    assign rv = rom(ri);
    reg [6:0] tcnt;
    wire tick = (tcnt == TICK_DIV-1);
    always @(posedge clk) tcnt <= (rst || tick) ? 7'd0 : tcnt + 7'd1;

    localparam ST_WAIT = 2'd0, ST_SEND = 2'd1, ST_DONE = 2'd2;
    reg [1:0]  state;
    reg [2:0]  ri;
    reg [4:0]  sym;
    reg [1:0]  ph;
    reg [26:0] sh;
    reg [19:0] gap;
    reg        sda_o, sda_oe;
    assign sda = sda_oe ? sda_o : 1'bz;

    always @(posedge clk) begin
        if (rst) begin
            scl <= 1'b1; sda_o <= 1'b1; sda_oe <= 1'b1; done <= 1'b0;
            ri <= 3'd0; state <= ST_WAIT; gap <= 20'd0; sym <= 5'd0; ph <= 2'd0;
        end else begin
            case (state)
                ST_WAIT: begin
                    scl <= 1'b1; sda_o <= 1'b1; sda_oe <= 1'b1;
                    if (gap == 20'd270000) begin          // ~10 ms before every write
                        gap <= 20'd0;
                        sh  <= {8'h42, 1'b1, rv[15:8], 1'b1, rv[7:0], 1'b1};
                        sym <= 5'd0; ph <= 2'd0;
                        state <= ST_SEND;
                    end else gap <= gap + 20'd1;
                end
                ST_SEND: if (tick) begin
                    ph <= ph + 2'd1;
                    if (sym == 5'd0) begin                 // START
                        case (ph)
                            2'd0: begin scl <= 1'b1; sda_o <= 1'b1; sda_oe <= 1'b1; end
                            2'd1: sda_o <= 1'b0;
                            2'd3: begin scl <= 1'b0; sym <= 5'd1; end
                            default: ;
                        endcase
                    end else if (sym <= 5'd27) begin       // 27 bits: ID,ack,reg,ack,val,ack
                        case (ph)
                            2'd0: begin
                                scl   <= 1'b0;
                                sda_o <= sh[26];
                                sda_oe <= !(sym == 5'd9 || sym == 5'd18 || sym == 5'd27); // release on ACK slot
                            end
                            2'd1: scl <= 1'b1;
                            2'd3: begin scl <= 1'b0; sh <= {sh[25:0], 1'b1}; sym <= sym + 5'd1; end
                            default: ;
                        endcase
                    end else begin                         // STOP
                        case (ph)
                            2'd0: begin scl <= 1'b0; sda_o <= 1'b0; sda_oe <= 1'b1; end
                            2'd1: scl <= 1'b1;
                            2'd2: sda_o <= 1'b1;
                            2'd3: begin
                                if (ri == NREG-1) state <= ST_DONE;
                                else begin ri <= ri + 3'd1; state <= ST_WAIT; end
                            end
                        endcase
                    end
                end
                ST_DONE: begin done <= 1'b1; scl <= 1'b1; sda_oe <= 1'b0; end
                default: state <= ST_WAIT;
            endcase
        end
    end
endmodule
