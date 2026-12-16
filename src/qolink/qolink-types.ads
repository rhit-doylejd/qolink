--  QOLink.Types: data the driver hands to and receives from its users.
--
--  Pure logic, no hardware access, fully proved by GNATprove. The payload
--  packing contracts pin down the byte order chosen in ADR-0010: big-endian,
--  matching spec v1's "most-significant bit first". Byte 0 of a payload is
--  bits [31:24] of payload word 0, and word 0 is the first word written to
--  TX_PAYLOAD (ADR-0008).

with Interfaces; use Interfaces;
with QOLink.Protocol; use QOLink.Protocol;

package QOLink.Types
  with SPARK_Mode
is

   ---------------------------------------------------------------------------
   --  Payload: fixed 32 bytes (ADR-0005), carried as eight 32-bit words
   ---------------------------------------------------------------------------
   type Byte_Index is range 0 .. 31;
   type Word_Index is range 0 .. 7;
   subtype Byte_Lane is Natural range 0 .. 3;   --  byte position in a word

   type Payload       is array (Byte_Index) of Unsigned_8;
   type Payload_Words is array (Word_Index) of Unsigned_32;

   Zero_Payload : constant Payload := [others => 0];

   --  Which word, and which byte within it, holds payload byte I.
   function Word_Of (I : Byte_Index) return Word_Index is
     (Word_Index (I / 4));
   function Lane_Of (I : Byte_Index) return Byte_Lane is
     (Natural (I mod 4));

   --  One byte lane of a word; lane 0 is bits [31:24] (big-endian).
   function Lane (W : Unsigned_32; L : Byte_Lane) return Unsigned_8 is
     (case L is
         when 0 => Unsigned_8 (Shift_Right (W, 24) and 16#FF#),
         when 1 => Unsigned_8 (Shift_Right (W, 16) and 16#FF#),
         when 2 => Unsigned_8 (Shift_Right (W, 8) and 16#FF#),
         when 3 => Unsigned_8 (W and 16#FF#));

   --  Pack four bytes into a word, B0 in the most significant lane.
   function Pack (B0, B1, B2, B3 : Unsigned_8) return Unsigned_32 is
     (Shift_Left (Unsigned_32 (B0), 24)
      or Shift_Left (Unsigned_32 (B1), 16)
      or Shift_Left (Unsigned_32 (B2), 8)
      or Unsigned_32 (B3));

   --  Payload -> words for TX_PAYLOAD. Every byte lands in its lane.
   function To_Words (P : Payload) return Payload_Words
   with
     Post =>
       (for all I in Byte_Index =>
          Lane (To_Words'Result (Word_Of (I)), Lane_Of (I)) = P (I));

   --  Words read from RX_PAYLOAD -> payload. Exact inverse of To_Words.
   function To_Payload (W : Payload_Words) return Payload
   with
     Post =>
       (for all I in Byte_Index =>
          To_Payload'Result (I) = Lane (W (Word_Of (I)), Lane_Of (I)));

   --  Proof that a payload survives the trip through the registers.
   procedure Lemma_Round_Trip (P : Payload)
   with
     Ghost,
     Post => To_Payload (To_Words (P)) = P;

   ---------------------------------------------------------------------------
   --  Class field as it appears in TX_COMMIT, RX_POP and RX_META
   ---------------------------------------------------------------------------
   type Class_Field is mod 2 ** 2;

   Control_Field : constant Class_Field := 2#11#;   --  gateware only

   function To_Field (C : Data_Class) return Class_Field is
     (case C is
         when Low    => 2#00#,
         when Medium => 2#01#,
         when High   => 2#10#);

   function Is_Data (F : Class_Field) return Boolean is
     (F /= Control_Field);

   function To_Class (F : Class_Field) return Data_Class is
     (case F is
         when 2#00#  => Low,
         when 2#01#  => Medium,
         when others => High)
   with
     Pre  => Is_Data (F),
     Post => To_Field (To_Class'Result) = F;

   ---------------------------------------------------------------------------
   --  Receive results
   ---------------------------------------------------------------------------
   type Receive_Result is
     (OK,               --  Frame holds a new frame of the requested class
      Empty,            --  nothing waiting for that class
      Hardware_Error);  --  RX_META disagreed with the class popped

   --  Link timestamps (RX_LATENCY, LINE_DELAY, RX_DIRECT_LATENCY) count
   --  80 ns ticks (spec v1, "Latency Measurement"). The CPU clock (MTIME)
   --  counts 10 ns ticks; one link tick is Link_Tick_CPU_Ticks of those.
   Link_Tick_Ns        : constant := 80;
   Link_Tick_CPU_Ticks : constant := 8;

   type RX_Frame is record
      Class          : Data_Class      := Low;
      Sequence       : Sequence_Number := 0;
      Data           : Payload         := Zero_Payload;
      Latency        : Unsigned_32     := 0;  --  TX + line + RX delay, link ticks
      Direct_Latency : Unsigned_32     := 0;  --  TS_D - TS_A, loopback only
      Missed         : Missed_Count    := 0;  --  frames of this class skipped
      Sequence_Error : Boolean         := False;
   end record;

   ---------------------------------------------------------------------------
   --  Statistics
   ---------------------------------------------------------------------------
   type Credit_Count is mod 2 ** 6;   --  0 .. 32 used (High has 32 slots)

   type Class_Counters is array (Data_Class) of Unsigned_32;
   type Class_Sums     is array (Data_Class) of Unsigned_64;
   type Class_Credits  is array (Data_Class) of Credit_Count;

   --  Counters wrap at 2**32, which takes far longer than any test run.
   --  Latency figures are RX_LATENCY values (80 ns link ticks) of the frames
   --  received; average = Latency_Sum / Received. Latency_Min stays at
   --  Unsigned_32'Last until the first frame of the class arrives.
   type Driver_Stats is record
      Sent            : Class_Counters := [others => 0];
      Received        : Class_Counters := [others => 0];
      Missed          : Class_Counters := [others => 0];
      Sequence_Errors : Class_Counters := [others => 0];
      Latency_Min     : Class_Counters := [others => Unsigned_32'Last];
      Latency_Max     : Class_Counters := [others => 0];
      Latency_Sum     : Class_Sums     := [others => 0];
      Hardware_Errors : Unsigned_32    := 0;
      Discarded       : Unsigned_32    := 0;   --  stale frames flushed on reset
      --  Read live from the gateware by Get_Stats:
      Credits         : Class_Credits  := [others => 0];
      CRC_Errors      : Error_Count    := 0;
      Aborted_Frames  : Error_Count    := 0;
      Line_Delay      : Unsigned_32    := 0;   --  80 ns link ticks
   end record;

end QOLink.Types;
