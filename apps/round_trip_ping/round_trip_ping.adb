with Last_Chance;
pragma Unreferenced (Last_Chance);
with Round_Trip;
with Test_Console;

--  Two-board round trip, board A: pings every class and reports round-trip
--  time and both one-way latencies. Board B runs round_trip_echo. Either
--  board can be started first.   make hw APP=round_trip_ping

procedure Round_Trip_Ping is
begin
   Test_Console.Start ("QOLink round trip: PING (board A)");
   Round_Trip.Run_Ping (Loopback => False);
end Round_Trip_Ping;
