--  Test_Console: printing and pass/fail bookkeeping for the test apps.
--
--  Not part of the driver. Checks are silent when they pass and print one
--  line when they fail. Messages are printed piece by piece (no "&" on
--  computed strings), because IMEM is only 16 KB.

with Interfaces;      use Interfaces;
with QOLink.Protocol; use QOLink.Protocol;
with QOLink.Types;    use QOLink.Types;

package Test_Console is

   Failures : Natural := 0;

   procedure Start (Title : String);   --  initialise the UART, print a title

   procedure Put      (S : String);
   procedure Put_Line (S : String);

   procedure Put (S : Link_State);
   procedure Put (R : Send_Result);
   procedure Put (R : Receive_Result);
   procedure Put (C : Data_Class);

   procedure Put_Dec (Value : Unsigned_32);
   procedure Put_Dec (Value : Unsigned_64);

   --  Two hex digits, e.g. "0F".
   procedure Put_Hex (Value : Unsigned_8);

   --  Ticks of the 100 MHz CPU clock (MTIME), printed as microseconds:
   --  "161.00 us".
   procedure Put_Us (Ticks : Unsigned_64);

   --  80 ns link ticks (RX_LATENCY, LINE_DELAY), printed as microseconds.
   procedure Put_Link_Time (Link_Ticks : Unsigned_64);

   --  Spec v1 maximum latency per class, doubled and rounded up: how long
   --  to wait for a frame or a reply before calling it lost.
   Class_Timeout_Ms : constant array (Data_Class) of Natural :=
     [Low => 350, Medium => 50, High => 10];

   --  "  What Value"
   procedure Put_Value (What : String; Value : Unsigned_32);

   ---------------------------------------------------------------------------
   --  Checks
   ---------------------------------------------------------------------------
   procedure Check (What : String; Condition : Boolean);
   procedure Check (What : String; Class : Data_Class; Condition : Boolean);
   procedure Check_State (What : String; Expected : Link_State);
   procedure Check_Send (What : String; Got, Expected : Send_Result);
   procedure Check_Receive
     (Class : Data_Class; Got, Expected : Receive_Result);

   --  Print "  OK" if no check failed since Failures was Before.
   procedure Done (Before : Natural);

   --  Print PASS or FAIL for the whole run.
   procedure Verdict;

   ---------------------------------------------------------------------------
   --  Driver statistics as a table
   ---------------------------------------------------------------------------
   procedure Put_Stats;

   ---------------------------------------------------------------------------
   --  Time
   ---------------------------------------------------------------------------
   function Now return Unsigned_64;
   function Elapsed_Ms (Start : Unsigned_64) return Unsigned_64;
   procedure Wait_Ms (Ms : Natural);

end Test_Console;
