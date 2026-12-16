with Last_Chance;
pragma Unreferenced (Last_Chance);
with Message_Demo;
with Test_Console;

--  Two-board message demo, board A: type a line, then the line, 256 raw
--  bytes and 100 digits go to board B and back on every class.
--  Board B runs message_demo_b. Either board can start first.
--     make hw APP=message_demo_a

procedure Message_Demo_A is
begin
   Test_Console.Start ("QOLink message demo: SENDER (board A)");
   Message_Demo.Run_Sender (Loopback => False);
end Message_Demo_A;
