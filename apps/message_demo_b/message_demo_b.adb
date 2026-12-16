with Last_Chance;
pragma Unreferenced (Last_Chance);
with Message_Demo;
with Test_Console;

--  Two-board message demo, board B: shows every message it receives and
--  sends it back on the same class. Board A runs message_demo_a.
--     make hw APP=message_demo_b

procedure Message_Demo_B is
begin
   Test_Console.Start ("QOLink message demo: ECHO (board B)");
   Message_Demo.Run_Echo;
end Message_Demo_B;
