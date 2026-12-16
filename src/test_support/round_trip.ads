--  Round_Trip: the two-board round-trip test (payload: Round_Trip_Format).
--
--  Board A runs Run_Ping, board B runs Run_Echo. A sends Rounds_Per_Class
--  pings on each class (High, Medium, then Low), one at a time, and waits
--  for each echo. For every round it records:
--
--    round trip   MTIME at echo arrival - MTIME at send, on board A. This
--                 includes both boards' software, not just the link.
--    A -> B       RX_LATENCY that board B measured for the ping (it returns
--                 the value in the echo), 80 ns link ticks.
--    B -> A       RX_LATENCY that board A measured for the echo.
--
--  A -> B plus B -> A should be a little below the round trip; the gap is
--  the software time on both boards. That comparison is the two-board check
--  of the ADR-0005 latency method.
--
--  Run_Ping also answers any ping it receives. In internal loopback
--  (round_trip_self) its own pings come back as pings, it echoes them, and
--  the echoes come back: the whole exchange runs on one board.

package Round_Trip is

   --  Waits per round (reply) and for TX room come from
   --  Test_Console.Class_Timeout_Ms (spec v1 latencies, doubled).
   Rounds_Per_Class : constant := 1_000;
   Report_Every_Ms  : constant := 5_000;

   --  Ping every class, print the results, then PASS or FAIL.
   procedure Run_Ping (Loopback : Boolean);

   --  Echo every ping, forever, with a status line every Report_Every_Ms.
   procedure Run_Echo;

end Round_Trip;
