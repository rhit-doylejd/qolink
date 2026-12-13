`timescale 1ns / 1ps

module manchester_decoder(
input clk, reset,
//from physical layer
input byte_stream,
input half_sample,
//to deframer
output reg [7:0] receive_data,
output reg receive_start,
output reg receive_valid,
input receive_ready,
output reg error_det
);

//states
localparam  IDLE = 2'd0,
            DATA = 2'd1,
            DROP = 2'd2; //if transmission error
reg [1:0] state;

reg [2:0] history; //save 3 half-bits to detect start

//current received
reg first_half; //first half manchester bit
reg half_index; //tracks which half of bit is being received
reg [2:0] bit_index; //bit in byte index
reg [5:0] byte_index; //byte in frame index
reg [6:0] byte_shift; //last seven decoded bits

wire output_available; //handshake
assign output_available = !receive_valid || receive_ready;
always @(posedge clk or posedge reset) begin
    if(reset) begin
        state <= IDLE;

        //clear registers
        history <= 0;
        first_half <= 0;
        half_index <= 0;
        bit_index <= 0;
        byte_index <= 0;
        byte_shift <= 0;

        receive_data <= 0;
        receive_start <= 0;
        receive_valid <= 0;
        error_det <= 0;
    end
    else begin
        error_det <= 0;

        if(receive_valid && receive_ready) begin //reset valid flag once byte accepted
            receive_valid <= 0;
            receive_start <= 0;
        end

        if(half_sample) begin
            case(state)
                IDLE: begin
                    history <= {history[1:0], byte_stream};

                    if({history, byte_stream} == 4'b1100) begin
                        history <= 0;
                        bit_index <= 0;
                        byte_index <= 0;
                        half_index <= 0;
                        state <= DATA;
                    end
                end

                DATA, DROP: begin
                    if(!half_index) begin
                        first_half <= byte_stream;
                        half_index <= 1;
                    end
                    else begin
                        half_index <= 0;

                        if(state == DATA) begin
                            if((first_half == byte_stream) ||
                               ((bit_index == 7) && !output_available)) begin
                                error_det <= 1;
                                receive_valid <= 0;
                                receive_start <= 0;
                                state <= DROP;
                            end
                            else begin
                                byte_shift <= {byte_shift[5:0], byte_stream};

                                if(bit_index == 7) begin
                                    receive_data <= {byte_shift, byte_stream};
                                    receive_start <= (byte_index == 0);
                                    receive_valid <= 1;
                                end
                            end
                        end

                        if(bit_index == 7) begin
                            bit_index <= 0;

                            if(byte_index == 39) begin
                                byte_index <= 0;
                                state <= IDLE;
                            end
                            else byte_index <= byte_index + 1;
                        end
                        else bit_index <= bit_index + 1;
                    end
                end
            endcase
        end
    end
end

endmodule