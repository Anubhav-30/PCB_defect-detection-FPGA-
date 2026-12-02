module frame_ram (           // 160x120 x 8-bit gray frame
    input wire clk, we,
    input wire [14:0] waddr, input wire [7:0] wdata,
    input wire [14:0] raddr, output reg [7:0] rdata);
    reg [7:0] mem [0:19199];
    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end
endmodule

module tmpl_ram (            // 160x120 x 1-bit golden template (the XNOR "weights")
    input wire clk, we,
    input wire [14:0] waddr, input wire wdata,
    input wire [14:0] raddr, output reg rdata);
    reg mem [0:19199];
    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end
endmodule
