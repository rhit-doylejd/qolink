`timescale 1ns / 1ps
module manchester_encoder #(
parameter HALF_BIT_CYCLE = 25) //25 cycles at 10 ns per cycle 250 ns for 4Mbaud rate
(
input clk, reset,
//from framer
input [7:0] transmit_data,
input transmit_start,
input transmit_valid,
output transmit_ready,

output timestamp_req, //timestamp B capture signal
output reg byte_stream //to physical layer
);

//states
localparam  IDLE = 2'd0,
            START = 2'd1,
            DATA = 2'd2;
reg [1:0] state;
reg [4:0] counter; //counts to 25 cycles per half bit
wire half_tick;

//registers for current transmission
reg [7:0] byte_reg;
reg [2:0] bit_index; //index for current byte
reg half_index; //tracks which half its on
reg [5:0] byte_index; //index for byte within packet
reg [1:0] start_index; //index for SFD
reg idle_level;

wire transmit_accept;

//constant assignments
assign half_tick = (counter == 5'd24);
assign transmit_ready = !reset && half_tick && ((state == IDLE) || ((state == DATA) && (bit_index == 7) && (half_index == 1) && (byte_index != 39))); //if no pending bytes then ready to transmit
assign transmit_accept = transmit_valid && transmit_ready;
assign timestamp_req = transmit_accept && transmit_start && (state == IDLE); //request timestamp B when first half of J starts

always @(posedge clk or posedge reset) begin
    if(reset) begin
        state <= IDLE;
        counter <= 0;
        //clear registers/incdices
        byte_reg <= 0;
        bit_index <= 0;
        half_index <= 0;
        byte_index <= 0;
        start_index <= 0;
        
        idle_level <= 1;
        byte_stream <= 0;
    end
    else begin
        if(half_tick) counter <= 0; //half bit every 25 cycles
        else counter <= counter + 1;
        if(half_tick) begin
            case(state)
                IDLE: begin
                    if(transmit_accept && transmit_start) begin
                        byte_reg <= transmit_data;
                        //clear indices
                        byte_index <= 0;
                        bit_index <= 0;
                        half_index <= 0;
                        //start transmitting J
                        byte_stream <= 1;
                        start_index <= 1;
                        state <= START;
                    end
                    else begin
                        //IDLE PATTERN
                        byte_stream <= idle_level;
                        idle_level <= ~idle_level;
                    end  
                end
                START: begin
                    if(start_index == 1) byte_stream <= 1; //finish sending J
                    else byte_stream <= 0; //send K
                    if(start_index == 3) begin //SFD sent
                        start_index <= 0;
                        state <= DATA;
                    end
                    else start_index <= start_index + 1;
                end
                DATA: begin
                    //encode data
                    if(!half_index) begin
                        byte_stream <= ~byte_reg[7 - bit_index];
                        half_index <= 1;
                    end
                    else begin
                        byte_stream <= byte_reg[7 - bit_index];
                        half_index <= 0;
                        if(bit_index == 7) begin //if byte done
                            bit_index <= 0;
                            if(byte_index == 39) begin //if frame done
                                byte_index <= 0;
                                idle_level <= 1;
                                state <= IDLE;
                            end
                            else if(transmit_accept && !transmit_start) begin
                                byte_reg <= transmit_data;
                                byte_index <= byte_index + 1;
                            end
                            else begin //error handling
                                byte_index <= 0;
                                idle_level <= 1;
                                state <= IDLE;
                            end
                        end
                        else bit_index <= bit_index + 1;
                    end     
                end
            endcase
        end
    end
end
endmodule