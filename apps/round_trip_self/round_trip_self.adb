with Last_Chance;
pragma Unreferenced (Last_Chance);
with Round_Trip;
with Test_Console;

--  The round-trip test on one board in internal loopback: the board echoes
--  its own pings. Exercises all of the ping/echo software before a second
--  board is wired up.   make hw APP=round_trip_self  (or make sim)

procedure Round_Trip_Self is
begin
   Test_Console.Start ("QOLink round trip: PING + ECHO on one board (loopback)");
   Round_Trip.Run_Ping (Loopback => True);
end Round_Trip_Self;
