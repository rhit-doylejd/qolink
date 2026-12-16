// TEMPORARY COPY of verilog/rtl/crc32_byte_new.v from origin/verilog_testing (commit eacd2b7),
// module renamed to crc32_byte_new_temp so it cannot clash with the original. Used by
// qolink_link_temp.v for the two-board demo. Replace with the team's final file.
`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 12/02/2026 04:17:07 PM
// Design Name: 
// Module Name: crc32_byte_new
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments: hopefully the final version, modified to start immediately upon receiving the header byte
// 
//////////////////////////////////////////////////////////////////////////////////


module crc32_byte_new_temp(
input clk,
input [7:0] in, 
input reset, enable, //Uses 8 bits per clock cycle as an input rather than a single bit
output [31:0] out,
input header_byte); //start crc upon receiving 1st byte

reg [31:0] crc;
reg [31:0] crc_store; //used for holding a current crc value as it iterates through the stream 
integer i; //Loop counter, this implementation relies on Vivado synthesis to unroll the for loop 

assign out = crc ^ 32'hFFFFFFFF;

always @(*) begin
    if(header_byte) crc_store = 32'hFFFFFFFF;
    else crc_store = crc;
    
    for (i = 7; i >= 0; i = i - 1) begin //similar process to the crc32, but in a for loop checking through a byte
        if (crc_store[31]^in[i])
            crc_store = (crc_store << 1) ^ 32'h04C11DB7;
        else crc_store = crc_store << 1;     
    end
end

always@(posedge clk or posedge reset) begin //trigger on either clock edge or async reset
    if(reset) crc <= 32'hFFFFFFFF; //reset after input is done sending
    else if(enable==1) crc <= crc_store;
    end
endmodule
