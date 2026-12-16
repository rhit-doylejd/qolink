--  Message_Demo: the two-board round-trip demonstration (QOLink.Messages).
--
--  Board A (Run_Sender) asks the operator to type a line, then sends three
--  messages on every class (High, Medium, Low), one at a time:
--
--    Text      the line typed on board A's terminal (up to 200 characters)
--    Binary    all 256 byte values, 00 .. FF: raw bytes, not text
--    Numbers   the digit text "0123456789" repeated, 100 characters
--
--  Board B (Run_Echo) reassembles each message, shows it on its terminal
--  (text as text, binary as a hex dump, numbers as text), and sends it back
--  on the same class. Board A checks every echo byte for byte and prints
--  the round-trip time and the one-way latency of the returning frames.
--
--  9 exchanges in all (3 messages x 3 classes); PASS if every echo matches.
--
--  In internal loopback (message_demo_self) board A echoes its own
--  messages, so the whole exchange runs on one board.

package Message_Demo is

   Text_Max_Length  : constant := 200;
   Numbers_Length   : constant := 100;
   Reply_Timeout_Ms : constant := 2_000;   --  whole message there and back

   procedure Run_Sender (Loopback : Boolean);

   --  Echo every message, forever.
   procedure Run_Echo;

end Message_Demo;
