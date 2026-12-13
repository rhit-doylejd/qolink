with Last_Chance;
pragma Unreferenced (Last_Chance);
with Link_Tests;
with Test_Console;

--  Driver bring-up test in external loopback (ADR-0009 stage 2): a jumper
--  connects this board's link TX pin to its own RX pin. Adds the I/O
--  buffers, pins and real signal timing to what link_test covers.
--  Test 6 asks you to pull and refit the jumper.
--     make hw APP=external_loopback_test

procedure External_Loopback_Test is
begin
   Test_Console.Start ("QOLink link test: external loopback (TX->RX jumper)");
   Link_Tests.Run (Internal_Loopback => False);
end External_Loopback_Test;
