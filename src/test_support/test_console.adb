with NEORV32.MTime;
with NEORV32.UART0;
with QOLink.Driver;

package body Test_Console is

   package UART   renames NEORV32.UART0;
   package MTime  renames NEORV32.MTime;
   package Driver renames QOLink.Driver;

   procedure Start (Title : String) is
   begin
      UART.Initialize (Baud => 115_200);
      UART.Put_Line ("");
      UART.Put_Line (Title);
   end Start;

   procedure Put (S : String) is
   begin
      UART.Put (S);
   end Put;

   procedure Put_Line (S : String) is
   begin
      UART.Put_Line (S);
   end Put_Line;

   procedure Put (S : Link_State) is
   begin
      case S is
         when Down                => UART.Put ("Down");
         when Waiting_For_Partner => UART.Put ("Waiting_For_Partner");
         when Up                  => UART.Put ("Up");
         when Fault               => UART.Put ("Fault");
      end case;
   end Put;

   procedure Put (R : Send_Result) is
   begin
      case R is
         when OK         => UART.Put ("OK");
         when Link_Down  => UART.Put ("Link_Down");
         when Not_Ready  => UART.Put ("Not_Ready");
         when Link_Fault => UART.Put ("Link_Fault");
         when No_Room    => UART.Put ("No_Room");
      end case;
   end Put;

   procedure Put (R : Receive_Result) is
   begin
      case R is
         when OK             => UART.Put ("OK");
         when Empty          => UART.Put ("Empty");
         when Hardware_Error => UART.Put ("Hardware_Error");
      end case;
   end Put;

   procedure Put (C : Data_Class) is
   begin
      case C is
         when Low    => UART.Put ("Low");
         when Medium => UART.Put ("Medium");
         when High   => UART.Put ("High");
      end case;
   end Put;

   procedure Put_Dec (Value : Unsigned_64) is
      Buffer : String (1 .. 20);
      Pos    : Natural := Buffer'Last;
      V      : Unsigned_64 := Value;
   begin
      loop
         Buffer (Pos) := Character'Val (Character'Pos ('0') + V mod 10);
         V := V / 10;
         exit when V = 0;
         Pos := Pos - 1;
      end loop;
      UART.Put (Buffer (Pos .. Buffer'Last));
   end Put_Dec;

   procedure Put_Dec (Value : Unsigned_32) is
   begin
      Put_Dec (Unsigned_64 (Value));
   end Put_Dec;

   procedure Put_Hex (Value : Unsigned_8) is
      Hex : constant String := "0123456789ABCDEF";
   begin
      UART.Put (Hex (Hex'First + Natural (Value / 16)));
      UART.Put (Hex (Hex'First + Natural (Value mod 16)));
   end Put_Hex;

   procedure Put_Us (Ticks : Unsigned_64) is
      Per_Us   : constant := MTime.Ticks_Per_Microsecond;   --  100
      Hundreds : constant Unsigned_64 := (Ticks mod Per_Us) * 100 / Per_Us;
   begin
      Put_Dec (Ticks / Per_Us);
      UART.Put (".");
      if Hundreds < 10 then
         UART.Put ("0");
      end if;
      Put_Dec (Hundreds);
      UART.Put (" us");
   end Put_Us;

   procedure Put_Link_Time (Link_Ticks : Unsigned_64) is
   begin
      Put_Us (Link_Ticks * Link_Tick_CPU_Ticks);
   end Put_Link_Time;

   procedure Put_Value (What : String; Value : Unsigned_32) is
   begin
      UART.Put ("  ");
      UART.Put (What);
      UART.Put (" ");
      Put_Dec (Value);
      UART.Put_Line ("");
   end Put_Value;

   ---------------------------------------------------------------------------
   --  Checks
   ---------------------------------------------------------------------------
   procedure Failed is
   begin
      UART.Put_Line ("  FAIL");
      Failures := Failures + 1;
   end Failed;

   procedure Check (What : String; Condition : Boolean) is
   begin
      if not Condition then
         UART.Put ("  ");
         UART.Put (What);
         Failed;
      end if;
   end Check;

   procedure Check (What : String; Class : Data_Class; Condition : Boolean) is
   begin
      if not Condition then
         UART.Put ("  ");
         UART.Put (What);
         UART.Put (" ");
         Put (Class);
         Failed;
      end if;
   end Check;

   procedure Check_State (What : String; Expected : Link_State) is
   begin
      if Driver.State /= Expected then
         UART.Put ("  ");
         UART.Put (What);
         UART.Put (": state ");
         Put (Driver.State);
         Failed;
      end if;
   end Check_State;

   procedure Check_Send (What : String; Got, Expected : Send_Result) is
   begin
      if Got /= Expected then
         UART.Put ("  ");
         UART.Put (What);
         UART.Put (": ");
         Put (Got);
         Failed;
      end if;
   end Check_Send;

   procedure Check_Receive
     (Class : Data_Class; Got, Expected : Receive_Result) is
   begin
      if Got /= Expected then
         UART.Put ("  receive ");
         Put (Class);
         UART.Put (": ");
         Put (Got);
         Failed;
      end if;
   end Check_Receive;

   procedure Done (Before : Natural) is
   begin
      if Failures = Before then
         UART.Put_Line ("  OK");
      end if;
   end Done;

   procedure Verdict is
   begin
      if Failures = 0 then
         UART.Put_Line ("PASS");
      else
         UART.Put ("FAIL (");
         Put_Dec (Unsigned_32 (Failures));
         UART.Put_Line (" failed checks)");
      end if;
   end Verdict;

   ---------------------------------------------------------------------------
   --  Statistics
   ---------------------------------------------------------------------------
   procedure Put_Stats is
      Stats : Driver_Stats;
   begin
      Driver.Get_Stats (Stats);
      UART.Put_Line ("Statistics (latency = RX_LATENCY, one way)");
      for C in Data_Class loop
         UART.Put ("  ");
         Put (C);
         UART.Put (": sent ");
         Put_Dec (Stats.Sent (C));
         UART.Put (", received ");
         Put_Dec (Stats.Received (C));
         UART.Put (", missed ");
         Put_Dec (Stats.Missed (C));
         UART.Put (", seq errors ");
         Put_Dec (Stats.Sequence_Errors (C));
         UART.Put (", credits ");
         Put_Dec (Unsigned_32 (Stats.Credits (C)));
         UART.Put_Line ("");
         if Stats.Received (C) > 0 then
            UART.Put ("    latency min ");
            Put_Link_Time (Unsigned_64 (Stats.Latency_Min (C)));
            UART.Put (", avg ");
            Put_Link_Time
              (Stats.Latency_Sum (C) / Unsigned_64 (Stats.Received (C)));
            UART.Put (", max ");
            Put_Link_Time (Unsigned_64 (Stats.Latency_Max (C)));
            UART.Put_Line ("");
         end if;
      end loop;
      UART.Put ("  CRC errors ");
      Put_Dec (Unsigned_32 (Stats.CRC_Errors));
      UART.Put (", aborted ");
      Put_Dec (Unsigned_32 (Stats.Aborted_Frames));
      UART.Put (", hardware errors ");
      Put_Dec (Stats.Hardware_Errors);
      UART.Put (", discarded ");
      Put_Dec (Stats.Discarded);
      UART.Put_Line ("");
      UART.Put ("  line delay ");
      Put_Link_Time (Unsigned_64 (Stats.Line_Delay));
      UART.Put_Line ("");
   end Put_Stats;

   ---------------------------------------------------------------------------
   --  Time
   ---------------------------------------------------------------------------
   function Now return Unsigned_64 is (MTime.Clock);

   function Elapsed_Ms (Start : Unsigned_64) return Unsigned_64 is
     ((MTime.Clock - Start) / MTime.Ticks_Per_Millisecond);

   procedure Wait_Ms (Ms : Natural) is
      Start : constant Unsigned_64 := MTime.Clock;
   begin
      while Elapsed_Ms (Start) < Unsigned_64 (Ms) loop
         null;
      end loop;
   end Wait_Ms;

end Test_Console;
