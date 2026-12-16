--  Round_Trip_Format: the payload layout used by the round-trip test apps.
--
--  The pinging board sends a Ping; the echoing board answers with an Echo
--  on the same class, carrying the ping back unchanged except for the
--  magic byte and two fields it fills in. All multi-byte fields are
--  big-endian, like the rest of QOLink (spec v1).
--
--    Byte    Field          Ping                    Echo
--    0       magic          'P'                     'E'
--    1       class          class of the ping       same
--    2..5    round          round number            same
--    6..13   sent at        pinger's MTIME at send  same
--    14..17  latency in     0                       echoer's RX_LATENCY of
--                                                   the ping (A -> B, ticks)
--    18..21  echo count     0                       echoes sent so far
--    22..31  filler         f (round, position)     same
--
--  The filler lets the pinger check that the payload survived both trips.

with Interfaces;      use Interfaces;
with QOLink.Protocol; use QOLink.Protocol;
with QOLink.Types;    use QOLink.Types;

package Round_Trip_Format
  with SPARK_Mode
is

   Ping_Magic : constant Unsigned_8 := Character'Pos ('P');
   Echo_Magic : constant Unsigned_8 := Character'Pos ('E');

   function Make_Ping
     (Class : Data_Class; Round : Unsigned_32; Sent_At : Unsigned_64)
      return Payload;

   function Is_Ping (P : Payload) return Boolean is (P (0) = Ping_Magic);
   function Is_Echo (P : Payload) return Boolean is (P (0) = Echo_Magic);

   --  The echo for Ping, as the echoing board sends it back.
   function Make_Echo
     (Ping : Payload; Latency_In : Unsigned_32; Echo_Count : Unsigned_32)
      return Payload
   with Post => Is_Echo (Make_Echo'Result);

   --  True if Echo answers the ping of Class and Round, with the class,
   --  round and filler intact.
   function Is_Echo_Of
     (Echo : Payload; Class : Data_Class; Round : Unsigned_32)
      return Boolean;

   function Round_Of      (P : Payload) return Unsigned_32;
   function Sent_At_Of    (P : Payload) return Unsigned_64;
   function Latency_In_Of (P : Payload) return Unsigned_32;
   function Echo_Count_Of (P : Payload) return Unsigned_32;

end Round_Trip_Format;
