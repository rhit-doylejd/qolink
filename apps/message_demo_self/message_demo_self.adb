with Last_Chance;
pragma Unreferenced (Last_Chance);
with Message_Demo;
with Test_Console;

--  The message demo on one board in internal loopback: the board echoes
--  its own messages. Use before the two boards are wired together, and in
--  system simulation (sends a fixed text instead of asking).
--     make hw APP=message_demo_self  /  make sim APP=message_demo_self

procedure Message_Demo_Self is
begin
   Test_Console.Start ("QOLink message demo: SENDER + ECHO on one board (loopback)");
   Message_Demo.Run_Sender (Loopback => True);
end Message_Demo_Self;
