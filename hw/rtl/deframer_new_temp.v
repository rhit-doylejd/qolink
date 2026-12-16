// TEMPORARY COPY of verilog/rtl/deframer_new.v from origin/verilog_testing (commit eacd2b7),
// module renamed to deframer_new_temp so it cannot clash with the original. Used by
// qolink_link_temp.v for the two-board demo. Replace with the team's final file.
`timescale 1ns / 1ps
//new version of the deframer, trying to eliminate internal pauses and allow for internal buffering 
//in order to make it so it functions with a continuous input stream
module deframer_new_temp( //signals are similar to framer, except with error field for CRC check
//Control Signals
input clk, reset,
output busy, 
output reg done, error, //error is new, from CRC check

//interpreted from received signal (output frame)
output reg [1:0] class, 
output reg [5:0] sequence,
output reg [23:0] delay,
output reg [255:0] payload,

output reg packet_valid,//output registers have a valid packet to send to FIFOs
input packet_ready, //receiving FIFOs ready to receive packet
input [7:0] receive_data, //current byte from stream being read
input receive_start, //current input byte is header byte
input receive_valid, //current input byte exists
output receive_ready); //shows if deframer can accept an input byte

localparam  IDLE = 2'd0, //default idle state, also accept header during this state if it arrives
            TIMESTAMP = 2'd1, //get 3 delay bytes from timestamp module
            PAYLOAD = 2'd2, //get 32 payload bytes 
            FCS = 2'd3; //check against received FCS for errors
            
reg [1:0] state; //current state
//registers for extracted fields that need to be processed
reg [31:0] fcs_reg; //give to CRC module to check

//indices
reg [1:0] byte_index; //byte within non-payload field
reg [4:0] payload_index; //byte within payload field

//handshake wires
wire receive_accept;
wire packet_accept;
wire output_available;

//connects to the CRC module
wire crc_enable;
wire [7:0] crc_input;
wire [31:0] crc_output;
wire crc_header;

//interpreted from received signal (holding an input frame)
reg [1:0] class_reg;
reg [5:0] sequence_reg;
reg [23:0] delay_reg;
reg [255:0] payload_reg;

//constant assignments
assign busy = (state != IDLE);
assign receive_ready = !reset && !((state == FCS) && (byte_index == 3) && !output_available); //states that accept input bytes
assign receive_accept = receive_valid && receive_ready;
assign packet_accept = packet_valid && packet_ready; //packet transfers when both sides ready
assign output_available = !packet_valid || packet_ready;
//CRC control logic
assign crc_input = receive_data; //feed data as it arrives
assign crc_header = receive_accept && (state == IDLE) && receive_start; //one cycle pulse that starts the CRC when header is accepted
assign crc_enable = crc_header || (receive_accept && ((state == TIMESTAMP) || (state == PAYLOAD)));

//set up crc module
crc32_byte_new_temp crc_module(
    .clk(clk),
    .in(crc_input),
    .reset(reset),
    .enable(crc_enable),
    .out(crc_output),
    .header_byte(crc_header)
);

always @(posedge clk or posedge reset) begin
    if(reset) begin //clear all registers, set state to IDLE, set done to 0, set all indices to 0
        state <= IDLE;
        done <= 0;
        error <= 0;
        packet_valid <= 0;
        
        //clear output frame
        class <= 0;
        sequence <= 0;
        delay <= 0;
        payload <= 0;
        
        //clear incoming frame
        class_reg <= 0;
        sequence_reg <= 0;
        delay_reg <= 0;
        payload_reg <= 0;
        fcs_reg <= 0;
        
        //clear indices
        byte_index <= 0;
        payload_index <= 0;
    end
    else begin
        done <= 0;
        error <= 0;
        if(packet_accept) begin //lets a finished packet leave regardless of input byte status
            packet_valid <= 0;
            done <= 1;
        end
        case(state) //handle switching to next state and managing what needs to be done during a state
            IDLE: begin
                if(receive_accept && receive_start) begin //start interpreting data stream
                    class_reg <= receive_data[7:6]; //top 2 bits
                    sequence_reg <= receive_data [5:0]; //bottom 6 bits
                    state <= TIMESTAMP;
                end
            end
            
            TIMESTAMP: begin //send 3 timestamp bytes
                if(receive_accept) begin
                    delay_reg[23 - 8 * byte_index -: 8] <= receive_data;
                    if(byte_index == 2) begin
                        byte_index <= 0;
                        state <= PAYLOAD;
                    end
                    else byte_index <= byte_index + 1;
                end
            end
            
            PAYLOAD: begin //transmit through entire payload length, use payload_index up to 32 bytes
                if(receive_accept) begin
                    payload_reg[255 - 8 * payload_index -: 8] <= receive_data;
                    if(payload_index == 31) begin
                        payload_index <= 0;
                        state <= FCS;
                    end
                    else payload_index <= payload_index + 1;
                end
            end
            
            FCS: begin //receive and store the 4 byte FCS
                if(receive_accept) begin
                    fcs_reg[31 - 8 * byte_index -: 8] <= receive_data;
                    
                    if(byte_index == 3) begin
                        byte_index <= 0;
                        state <= IDLE;
                        
                        if({fcs_reg[31:8], receive_data} == crc_output) begin //using the last byte input instead of waiting for it to be put in the fcs reg
                            class <= class_reg;
                            sequence <= sequence_reg;
                            delay <= delay_reg;
                            payload <= payload_reg;
                            packet_valid <= 1;
                        end
                        else error <= 1;
                    end
                    else byte_index <= byte_index + 1;
                end
            end
        endcase
    end
end




endmodule
