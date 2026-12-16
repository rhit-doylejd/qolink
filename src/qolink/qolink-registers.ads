--  QOLink.Registers: the driver register map (ADR-0008, plus 0x6C from
--  ADR-0010, updated for spec v1). Must match hw/rtl/qolink_regs.v.
--
--  How registers are accessed:
--
--  *  Each register in Regs is a Register_Word, an atomic 32-bit value, so
--     every access is exactly one 32-bit load or store on the XBUS.
--  *  The *_Fields records describe the bits. They are ordinary (non-
--     volatile) records: read a register into an Unsigned_32, convert it
--     with To_Fields, then look at the fields. To write, build a record and
--     convert it with To_Word. This reads each register once, so all its
--     fields come from the same clock cycle.
--  *  No register changes when it is read (a pop is a write to RX_POP), so
--     Regs has no Effective_Reads. TX_COMMIT, RX_POP and LINK_CTRL[1] act
--     on the write, so it has Effective_Writes.

with Ada.Unchecked_Conversion;
with System;
with Interfaces;      use Interfaces;
with QOLink.Protocol; use QOLink.Protocol;
with QOLink.Types;    use QOLink.Types;

package QOLink.Registers
  with SPARK_Mode
is

   Base_Address : constant := 16#F000_0000#;

   type UInt2  is mod 2 ** 2  with Size => 2;
   type UInt3  is mod 2 ** 3  with Size => 3;
   type UInt5  is mod 2 ** 5  with Size => 5;
   type UInt6  is mod 2 ** 6  with Size => 6;
   type UInt18 is mod 2 ** 18 with Size => 18;
   type UInt28 is mod 2 ** 28 with Size => 28;
   type UInt29 is mod 2 ** 29 with Size => 29;
   type UInt30 is mod 2 ** 30 with Size => 30;

   ---------------------------------------------------------------------------
   --  0x00 SCRATCH (R/W): bus sanity check, used by apps/scratch_test
   ---------------------------------------------------------------------------
   type Scratch_Register is record
      Byte_0 : Unsigned_8 := 0;
      Byte_1 : Unsigned_8 := 0;
      Byte_2 : Unsigned_8 := 0;
      Byte_3 : Unsigned_8 := 0;
   end record
     with Size => 32,
          Bit_Order => System.Low_Order_First,
          Volatile_Full_Access;

   for Scratch_Register use record
      Byte_0 at 0 range 0 .. 7;
      Byte_1 at 0 range 8 .. 15;
      Byte_2 at 0 range 16 .. 23;
      Byte_3 at 0 range 24 .. 31;
   end record;

   ---------------------------------------------------------------------------
   --  0x04 LINK_CTRL (R/W)
   ---------------------------------------------------------------------------
   type Link_Ctrl_Fields is record
      Loopback : Boolean := False;  --  [0] internal loopback (ADR-0009)
      Reset    : Boolean := False;  --  [1] link reset, self-clearing
      Reserved : UInt30  := 0;
   end record
     with Size => 32, Bit_Order => System.Low_Order_First;

   for Link_Ctrl_Fields use record
      Loopback at 0 range 0 .. 0;
      Reset    at 0 range 1 .. 1;
      Reserved at 0 range 2 .. 31;
   end record;

   ---------------------------------------------------------------------------
   --  0x08 LINK_STATUS (R)
   ---------------------------------------------------------------------------
   type Link_Status_Fields is record
      Signal_Detected : Boolean := False;  --  [0]
      Partner_Seen    : Boolean := False;  --  [1]
      Line_Delay_Valid : Boolean := False; --  [2]
      Credit_Timeout  : Boolean := False;  --  [3]
      Reserved        : UInt28  := 0;
   end record
     with Size => 32, Bit_Order => System.Low_Order_First;

   for Link_Status_Fields use record
      Signal_Detected at 0 range 0 .. 0;
      Partner_Seen    at 0 range 1 .. 1;
      Line_Delay_Valid at 0 range 2 .. 2;
      Credit_Timeout  at 0 range 3 .. 3;
      Reserved        at 0 range 4 .. 31;
   end record;

   ---------------------------------------------------------------------------
   --  0x0C TX_STATUS (R): credits and TX FIFO full, per class
   ---------------------------------------------------------------------------
   type TX_Status_Fields is record
      Credits_Low    : Credit_Count := 0;      --  [5:0]
      Reserved_0     : UInt2        := 0;
      Credits_Medium : Credit_Count := 0;      --  [13:8]
      Reserved_1     : UInt2        := 0;
      Credits_High   : Credit_Count := 0;      --  [21:16]
      Reserved_2     : UInt2        := 0;
      Full_Low       : Boolean      := False;  --  [24]
      Full_Medium    : Boolean      := False;  --  [25]
      Full_High      : Boolean      := False;  --  [26]
      Reserved_3     : UInt5        := 0;
   end record
     with Size => 32, Bit_Order => System.Low_Order_First;

   for TX_Status_Fields use record
      Credits_Low    at 0 range 0 .. 5;
      Reserved_0     at 0 range 6 .. 7;
      Credits_Medium at 0 range 8 .. 13;
      Reserved_1     at 0 range 14 .. 15;
      Credits_High   at 0 range 16 .. 21;
      Reserved_2     at 0 range 22 .. 23;
      Full_Low       at 0 range 24 .. 24;
      Full_Medium    at 0 range 25 .. 25;
      Full_High      at 0 range 26 .. 26;
      Reserved_3     at 0 range 27 .. 31;
   end record;

   ---------------------------------------------------------------------------
   --  0x10 TX_COMMIT (W) and 0x38 RX_POP (W): class select
   ---------------------------------------------------------------------------
   type Class_Select_Fields is record
      Class    : Class_Field := 0;  --  [1:0]
      Reserved : UInt30      := 0;
   end record
     with Size => 32, Bit_Order => System.Low_Order_First;

   for Class_Select_Fields use record
      Class    at 0 range 0 .. 1;
      Reserved at 0 range 2 .. 31;
   end record;

   ---------------------------------------------------------------------------
   --  0x34 RX_STATUS (R): a frame is waiting, per class
   ---------------------------------------------------------------------------
   type RX_Status_Fields is record
      Waiting_Low    : Boolean := False;  --  [0]
      Waiting_Medium : Boolean := False;  --  [1]
      Waiting_High   : Boolean := False;  --  [2]
      Reserved       : UInt29  := 0;
   end record
     with Size => 32, Bit_Order => System.Low_Order_First;

   for RX_Status_Fields use record
      Waiting_Low    at 0 range 0 .. 0;
      Waiting_Medium at 0 range 1 .. 1;
      Waiting_High   at 0 range 2 .. 2;
      Reserved       at 0 range 3 .. 31;
   end record;

   ---------------------------------------------------------------------------
   --  0x5C RX_META (R): class and sequence of the last popped frame
   ---------------------------------------------------------------------------
   type RX_Meta_Fields is record
      Class      : Class_Field     := 0;  --  [1:0]
      Reserved_0 : UInt6           := 0;
      Sequence   : Sequence_Number := 0;  --  [13:8]
      Reserved_1 : UInt18          := 0;
   end record
     with Size => 32, Bit_Order => System.Low_Order_First;

   for RX_Meta_Fields use record
      Class      at 0 range 0 .. 1;
      Reserved_0 at 0 range 2 .. 7;
      Sequence   at 0 range 8 .. 13;
      Reserved_1 at 0 range 14 .. 31;
   end record;

   ---------------------------------------------------------------------------
   --  0x64 ERROR_COUNTS (R): free-running 16-bit counters
   ---------------------------------------------------------------------------
   type Error_Counts_Fields is record
      CRC_Errors     : Error_Count := 0;  --  [15:0]
      Aborted_Frames : Error_Count := 0;  --  [31:16]
   end record
     with Size => 32, Bit_Order => System.Low_Order_First;

   for Error_Counts_Fields use record
      CRC_Errors     at 0 range 0 .. 15;
      Aborted_Frames at 0 range 16 .. 31;
   end record;

   ---------------------------------------------------------------------------
   --  Conversions between a raw 32-bit value and its fields
   ---------------------------------------------------------------------------
   function To_Fields is new Ada.Unchecked_Conversion
     (Unsigned_32, Link_Status_Fields);
   function To_Fields is new Ada.Unchecked_Conversion
     (Unsigned_32, TX_Status_Fields);
   function To_Fields is new Ada.Unchecked_Conversion
     (Unsigned_32, RX_Status_Fields);
   function To_Fields is new Ada.Unchecked_Conversion
     (Unsigned_32, RX_Meta_Fields);
   function To_Fields is new Ada.Unchecked_Conversion
     (Unsigned_32, Error_Counts_Fields);

   function To_Word is new Ada.Unchecked_Conversion
     (Link_Ctrl_Fields, Unsigned_32);
   function To_Word is new Ada.Unchecked_Conversion
     (Class_Select_Fields, Unsigned_32);

   ---------------------------------------------------------------------------
   --  The register block
   ---------------------------------------------------------------------------
   type Register_Word is new Unsigned_32 with Atomic;

   type Payload_Registers is array (Word_Index) of Register_Word
     with Component_Size => 32;

   type Register_Block is record
      Scratch           : Scratch_Register;   --  0x00 R/W
      Link_Ctrl         : Register_Word;      --  0x04 R/W
      Link_Status       : Register_Word;      --  0x08 R
      TX_Status         : Register_Word;      --  0x0C R
      TX_Commit         : Register_Word;      --  0x10 W
      TX_Payload        : Payload_Registers;  --  0x14 .. 0x30 W
      RX_Status         : Register_Word;      --  0x34 R
      RX_Pop            : Register_Word;      --  0x38 W
      RX_Payload        : Payload_Registers;  --  0x3C .. 0x58 R
      RX_Meta           : Register_Word;      --  0x5C R
      RX_Latency        : Register_Word;      --  0x60 R, 80 ns ticks
      Error_Counts      : Register_Word;      --  0x64 R
      Line_Delay        : Register_Word;      --  0x68 R, 80 ns ticks
      RX_Direct_Latency : Register_Word;      --  0x6C R, TS_D - TS_A (ADR-0010)
   end record
     with Volatile;

   for Register_Block use record
      Scratch           at 16#00# range 0 .. 31;
      Link_Ctrl         at 16#04# range 0 .. 31;
      Link_Status       at 16#08# range 0 .. 31;
      TX_Status         at 16#0C# range 0 .. 31;
      TX_Commit         at 16#10# range 0 .. 31;
      TX_Payload        at 16#14# range 0 .. 255;
      RX_Status         at 16#34# range 0 .. 31;
      RX_Pop            at 16#38# range 0 .. 31;
      RX_Payload        at 16#3C# range 0 .. 255;
      RX_Meta           at 16#5C# range 0 .. 31;
      RX_Latency        at 16#60# range 0 .. 31;
      Error_Counts      at 16#64# range 0 .. 31;
      Line_Delay        at 16#68# range 0 .. 31;
      RX_Direct_Latency at 16#6C# range 0 .. 31;
   end record;

   Regs : Register_Block
     with Import,
          Async_Readers,
          Async_Writers,
          Effective_Writes,
          Address => System'To_Address (Base_Address);

end QOLink.Registers;
