with Last_Chance;
pragma Unreferenced (Last_Chance);
with Link_Tests;
with Test_Console;

--  Driver bring-up test in internal loopback (ADR-0009 stage 1): the board
--  is its own partner (LINK_CTRL[0] = 1), no wiring needed. Also runs in
--  system simulation.   make hw APP=link_test  /  make sim APP=link_test

procedure Link_Test is
begin
   Test_Console.Start ("QOLink link test: internal loopback");
   Link_Tests.Run (Internal_Loopback => True);
end Link_Test;
