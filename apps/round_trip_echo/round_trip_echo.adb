with Last_Chance;
pragma Unreferenced (Last_Chance);
with Round_Trip;
with Test_Console;

--  Two-board round trip, board B: echoes every ping back on its own class,
--  forever, with a status line every 5 s. Board A runs round_trip_ping.
--     make hw APP=round_trip_echo

procedure Round_Trip_Echo is
begin
   Test_Console.Start ("QOLink round trip: ECHO (board B)");
   Round_Trip.Run_Echo;
end Round_Trip_Echo;
