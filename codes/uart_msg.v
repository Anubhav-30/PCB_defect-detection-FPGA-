module uart_tx #(parameter CLKS = 234) (     // 27 MHz / 115200
    input wire clk, input wire [7:0] data, input wire start,
    output reg tx = 1'b1, output reg busy = 1'b0);
    reg [8:0] cnt; reg [3:0] bn; reg [9:0] sh;
    always @(posedge clk) begin
        if (!busy) begin
            tx <= 1'b1;
            if (start) begin sh <= {1'b1, data, 1'b0}; busy <= 1'b1; cnt <= 9'd0; bn <= 4'd0; end
        end else begin
            tx <= sh[0];
            if (cnt == CLKS-1) begin
                cnt <= 9'd0; sh <= {1'b1, sh[9:1]}; bn <= bn + 4'd1;
                if (bn == 4'd9) busy <= 1'b0;
            end else cnt <= cnt + 9'd1;
        end
    end
endmodule

module uart_msg (
    input  wire clk, send,
    input  wire [2:0] sel,
    input  wire [1:0] status,
    input  wire [3:0] bx, input wire [2:0] by,
    input  wire [14:0] tot, input wire [9:0] idx, input wire [7:0] code,
    output wire busy, output wire tx);

    function [7:0] dg; input [3:0] v; begin dg = 8'd48 + v; end endfunction
    function [7:0] hx; input [3:0] v; begin hx = (v < 10) ? (8'd48 + v) : (8'd55 + v); end endfunction

    reg [47:0] s6;
    always @(*) case (status)
        2'd0: s6 = "OK    ";
        2'd1: s6 = "DEFECT";
        2'd2: s6 = "REFSET";
        default: s6 = "NO REF";
    endcase

    wire [3:0] d4 = tot / 10000;
    wire [3:0] d3 = (tot / 1000) % 10;
    wire [3:0] d2 = (tot / 100) % 10;
    wire [3:0] d1 = (tot / 10) % 10;
    wire [3:0] d0 = tot % 10;
    wire [3:0] i2 = (idx / 100) % 10;
    wire [3:0] i1 = (idx / 10) % 10;
    wire [3:0] i0 = idx % 10;

    reg [255:0] msg; reg [5:0] len, pos; reg act = 1'b0;
    reg [7:0] ud; reg ustart = 1'b0; wire ubusy;
    uart_tx u (.clk(clk), .data(ud), .start(ustart), .tx(tx), .busy(ubusy));
    assign busy = act;

    always @(posedge clk) begin
        ustart <= 1'b0;
        if (!act) begin
            if (send) begin
                case (sel)
                    3'd0: begin msg <= {"PCB ", s6, " X=", dg(bx), " Y=", dg({1'b0, by}), " M=",
                                        dg(d4), dg(d3), dg(d2), dg(d1), dg(d0), 8'h0D, 8'h0A, 32'h0}; len <= 6'd28; end
                    3'd1: begin msg <= {"SD SAVED #", dg(i2), dg(i1), dg(i0), 8'h0D, 8'h0A, 136'h0}; len <= 6'd15; end
                    3'd2: begin msg <= {"SD READY", 8'h0D, 8'h0A, 176'h0}; len <= 6'd10; end
                    3'd3: begin msg <= {"SD ERR ", hx(code[7:4]), hx(code[3:0]), 8'h0D, 8'h0A, 168'h0}; len <= 6'd11; end
                    3'd4: begin msg <= {"CAM TIMEOUT", 8'h0D, 8'h0A, 152'h0}; len <= 6'd13; end
                    default: begin msg <= {"NANO9K PCB INSPECT", 8'h0D, 8'h0A, 96'h0}; len <= 6'd20; end
                endcase
                pos <= 6'd0; act <= 1'b1;
            end
        end else if (!ubusy && !ustart) begin
            if (pos == len) act <= 1'b0;
            else begin ud <= msg[(8'd31 - pos) * 8 +: 8]; ustart <= 1'b1; pos <= pos + 6'd1; end
        end
    end
endmodule
