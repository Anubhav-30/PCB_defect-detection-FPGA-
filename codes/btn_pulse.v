// Debounced push-button -> one-cycle pulse on press (button is active-low)
module btn_pulse #(parameter DB = 540000) (   // 540000 clk @27MHz = 20 ms
    input  wire clk,
    input  wire rst,
    input  wire btn_n,
    output reg  pulse
);
    reg [1:0]  s;
    reg [19:0] c;
    reg        st;
    always @(posedge clk) begin
        if (rst) begin
            s <= 2'b11; c <= 20'd0; st <= 1'b1; pulse <= 1'b0;
        end else begin
            s     <= {s[0], btn_n};
            pulse <= 1'b0;
            if (s[1] != st) begin
                if (c == DB) begin
                    c  <= 20'd0;
                    st <= s[1];
                    if (!s[1]) pulse <= 1'b1;
                end else c <= c + 20'd1;
            end else c <= 20'd0;
        end
    end
endmodule
