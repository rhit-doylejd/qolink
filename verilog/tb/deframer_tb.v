`timescale 1ns / 1ps

module deframer_tb; //instantiating deframer as defined in deframer.v
reg clk, reset;
wire busy;
wire done, error;
wire [1:0] class;
wire [5:0] sequence;
wire [23:0] delay;
wire [255:0] payload;
wire packet_valid;
reg packet_ready;
reg [7:0] receive_data;
reg receive_start;
reg receive_valid;
wire receive_ready;
deframer_new dut(.clk(clk), .reset(reset), .busy(busy), .done(done), .error(error), 
    .class(class), .sequence(sequence), .delay(delay), .payload(payload),
    .packet_valid(packet_valid), .packet_ready(packet_ready), .receive_data(receive_data), .receive_start(receive_start),
    .receive_valid(receive_valid), .receive_ready(receive_ready));

reg [319:0] sample_frame; //simulated input from link
reg [255:0] sample_payload;
integer i;
integer framenum; //for sending multiple frames to test

initial begin
    clk = 0;
    reset = 1;
    packet_ready = 0; //ready to accept
    receive_data = 0; //empty byte as operation hasnt started
    receive_start = 0; //not yet starting transmission
    receive_valid = 0; //no byte available
    @(negedge clk);
    //building sample frame to match the transmit_tb sample transmission result
    for(i = 0; i < 32; i = i + 1) sample_payload[255 - 8*i -: 8] = i;
    sample_frame = {
        8'h80, //header
        24'h000003, //time delay
        sample_payload,
        32'h3eb2915d}; //FCS from transmit_tb
    @(negedge clk);
    reset = 0;
    for(framenum =  0; framenum < 2; framenum = framenum + 1) begin
        for(i = 319; i >= 7; i = i - 8) begin //transmit byte stream
            @(negedge clk);
            receive_data = sample_frame[i -: 8];
            receive_start = (i == 319);
            receive_valid = 1;
            @(posedge clk);
            while(!receive_ready) @(posedge clk);
        end
    end
    @(negedge clk);
    receive_start = 0; 
    receive_valid = 0;
    wait(done || error);
    @(negedge clk);
    $finish;
end
always #5 clk = ~clk;

initial begin //separate block for control signal
    wait(!reset);
    wait(!receive_ready);
    @(negedge clk);
    @(negedge clk);
    @(negedge clk);
    packet_ready = 1;
end
endmodule

