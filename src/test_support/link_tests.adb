with Interfaces;      use Interfaces;
with QOLink.Driver;
with QOLink.Protocol; use QOLink.Protocol;
with QOLink.Types;    use QOLink.Types;
with Test_Console;    use Test_Console;

package body Link_Tests is

   package Driver renames QOLink.Driver;

   Up_Timeout_Ms : constant := 100;

   --  Every byte depends on class, frame number and position, so a frame
   --  delivered to the wrong class, out of order or corrupted is caught.
   function Pattern (Class : Data_Class; N : Natural) return Payload is
      P : Payload;
   begin
      for I in Byte_Index loop
         P (I) := Unsigned_8
           ((Data_Class'Pos (Class) * 64 + N * 7 + Natural (I) * 13) mod 256);
      end loop;
      P (0) := Unsigned_8 (Data_Class'Pos (Class));
      P (1) := Unsigned_8 (N mod 256);
      return P;
   end Pattern;

   procedure Send_Frame (Class : Data_Class; N : Natural) is
      Result : Send_Result;
   begin
      Driver.Send (Class, Pattern (Class, N), Result);
      Check_Send ("send", Result, OK);
   end Send_Frame;

   --  A frame takes about 161 us on the line (spec v1, 2 Mbit/s), but may
   --  wait for its slot: allow the class's timeout.
   procedure Receive_Wait
     (Class : Data_Class; Frame : out RX_Frame; Result : out Receive_Result)
   is
      Start : constant Unsigned_64 := Now;
   begin
      loop
         Driver.Receive (Class, Frame, Result);
         exit when Result /= Empty
           or else Elapsed_Ms (Start) >= Unsigned_64 (Class_Timeout_Ms (Class));
      end loop;
   end Receive_Wait;

   procedure Expect_Frame
     (Class : Data_Class; N : Natural; Sequence : Sequence_Number)
   is
      Frame  : RX_Frame;
      Result : Receive_Result;
   begin
      Receive_Wait (Class, Frame, Result);
      Check_Receive (Class, Result, OK);
      if Result = OK then
         Check ("payload", Class, Frame.Data = Pattern (Class, N));
         Check ("sequence", Class, Frame.Sequence = Sequence);
         Check ("missed", Class, Frame.Missed = 0);
         Check ("sequence error", Class, not Frame.Sequence_Error);
      end if;
   end Expect_Frame;

   procedure Expect_Empty (Class : Data_Class) is
      Frame  : RX_Frame;
      Result : Receive_Result;
   begin
      Driver.Receive (Class, Frame, Result);
      Check_Receive (Class, Result, Empty);
   end Expect_Empty;

   --  Poll until the state is no longer From, or Ms passes.
   procedure Poll_While (From : Link_State; Ms : Natural) is
      Start : constant Unsigned_64 := Now;
   begin
      loop
         Driver.Poll;
         exit when Driver.State /= From
           or else Elapsed_Ms (Start) >= Unsigned_64 (Ms);
      end loop;
   end Poll_While;

   ---------------------------------------------------------------------------
   --  Tests
   ---------------------------------------------------------------------------
   procedure Test_Before_Up (Internal_Loopback : Boolean) is
      Before : constant Natural := Failures;
      Result : Send_Result;
   begin
      Put_Line ("Test 1: nothing is sent before the link is Up");
      Driver.Initialize (Loopback => Internal_Loopback);
      Check_State ("after Initialize", Down);
      Driver.Send (High, Pattern (High, 0), Result);
      Check_Send ("send while Down", Result, Link_Down);
      for C in Data_Class loop
         Expect_Empty (C);
      end loop;
      Done (Before);
   end Test_Before_Up;

   procedure Test_Link_Up (Link_Up : out Boolean) is
      Before : constant Natural := Failures;
   begin
      Put_Line ("Test 2: link comes Up");
      Driver.Wait_Until_Up (Up_Timeout_Ms, Link_Up);
      Check_State ("after 100 ms", Up);
      Done (Before);
   end Test_Link_Up;

   procedure Test_Each_Class is
      Before    : constant Natural := Failures;
      Per_Class : constant := 4;
      Frame     : RX_Frame;
      Result    : Receive_Result;
   begin
      Put_Line ("Test 3: each class carries frames intact and in order");
      for C in Data_Class loop
         for N in 0 .. Per_Class - 1 loop
            Send_Frame (C, N);
         end loop;
      end loop;

      for C in Data_Class loop
         --  First frame by hand, to print its latency (ADR-0009).
         Receive_Wait (C, Frame, Result);
         Check_Receive (C, Result, OK);
         if Result = OK then
            Check ("payload", C, Frame.Data = Pattern (C, 0));
            Check ("sequence", C, Frame.Sequence = 0);
            Put ("  ");
            Put (C);
            Put (": latency ");
            Put_Link_Time (Unsigned_64 (Frame.Latency));
            Put (", direct (TS_D - TS_A) ");
            Put_Link_Time (Unsigned_64 (Frame.Direct_Latency));
            Put_Line ("");
         end if;

         for N in 1 .. Per_Class - 1 loop
            Expect_Frame (C, N, Sequence_Number (N));
         end loop;
         Expect_Empty (C);
      end loop;
      Done (Before);
   end Test_Each_Class;

   --  High is served first: queue Low, then High, and check that the first
   --  frame to arrive (Receive_Next) is High. Sequences continue from Test 3.
   procedure Test_Priority is
      Before : constant Natural := Failures;
      Frame  : RX_Frame;
      Result : Receive_Result;
      Start  : Unsigned_64;
   begin
      Put_Line ("Test 4: Receive_Next returns High before Low");
      Send_Frame (Low, 50);
      Send_Frame (High, 50);
      Wait_Ms (Class_Timeout_Ms (Low));   --  both frames have arrived by now
      Start := Now;
      loop
         Driver.Receive_Next (Frame, Result);
         exit when Result /= Empty
           or else Elapsed_Ms (Start) >= Unsigned_64 (Class_Timeout_Ms (High));
      end loop;
      Check_Receive (High, Result, OK);
      if Result = OK then
         Check ("first frame was not", High, Frame.Class = High);
         Check ("payload", Frame.Class, Frame.Data = Pattern (Frame.Class, 50));
      end if;
      Driver.Receive_Next (Frame, Result);
      Check_Receive (Low, Result, OK);
      if Result = OK then
         Check ("second frame was not", Low, Frame.Class = Low);
      end if;
      Done (Before);
   end Test_Priority;

   --  Fill Low until the driver says No_Room, then drain everything.
   --  Low has sent 5 frames so far, so its sequence continues at 5.
   procedure Test_Back_Pressure is
      Before : constant Natural := Failures;
      First  : constant := 100;      --  pattern numbers for this test
      Limit  : constant := 4 * 64;   --  well past TX (64) + RX (16) slots
      Count  : Natural := 0;
      Result : Send_Result := OK;
   begin
      Put_Line ("Test 5: a full class returns No_Room and loses nothing");
      while Count < Limit loop
         Driver.Send (Low, Pattern (Low, First + Count), Result);
         exit when Result /= OK;
         Count := Count + 1;
      end loop;
      Put_Value ("frames accepted before No_Room:", Unsigned_32 (Count));
      Check_Send ("filling Low", Result, No_Room);
      Check ("fewer than a full Low TX FIFO accepted",
             Count >= Send_Slots (Low));

      for K in 0 .. Count - 1 loop
         Expect_Frame (Low, First + K, Sequence_Number ((5 + K) mod 64));
      end loop;
      Expect_Empty (Low);
      Done (Before);
   end Test_Back_Pressure;

   --  Remove the signal: Up -> Fault. Fault must hold until Reset_Link,
   --  even once the signal is back.
   procedure Test_Fault_And_Reset (Internal_Loopback : Boolean) is
      Before  : constant Natural := Failures;
      Result  : Send_Result;
      Link_Up : Boolean;
   begin
      Put_Line ("Test 6: signal loss faults the link; only reset recovers");
      if Internal_Loopback then
         Driver.Set_Loopback (False);
         Poll_While (Up, 50);
      else
         Put_Line ("  pull the TX->RX jumper now (10 s)");
         Poll_While (Up, 10_000);
      end if;

      if Driver.State = Up then
         Put_Line ("  link stayed Up  SKIPPED");
         if Internal_Loopback then
            Driver.Set_Loopback (True);
         end if;
         return;
      end if;

      Check_State ("after signal loss", Fault);
      Driver.Send (High, Pattern (High, 0), Result);
      Check_Send ("send while Fault", Result, Link_Fault);

      if Internal_Loopback then
         Driver.Set_Loopback (True);
         Poll_While (Fault, 5);
      else
         Put_Line ("  refit the jumper (10 s)");
         Poll_While (Fault, 10_000);
      end if;
      Check_State ("signal back, no reset", Fault);

      Driver.Reset_Link;
      Check_State ("after Reset_Link", Down);
      Driver.Wait_Until_Up (Up_Timeout_Ms, Link_Up);
      Check_State ("100 ms after reset", Up);

      if Link_Up then
         --  Sequence numbers restart at 0 after a link reset.
         Send_Frame (High, 200);
         Expect_Frame (High, 200, 0);
      end if;
      Done (Before);
   end Test_Fault_And_Reset;

   procedure Check_Stats is
      Stats : Driver_Stats;
   begin
      Driver.Get_Stats (Stats);
      for C in Data_Class loop
         Check ("missed frames on", C, Stats.Missed (C) = 0);
         Check ("sequence errors on", C, Stats.Sequence_Errors (C) = 0);
      end loop;
      Check ("hardware errors", Stats.Hardware_Errors = 0);
   end Check_Stats;

   ---------
   -- Run --
   ---------

   procedure Run (Internal_Loopback : Boolean) is
      Link_Up : Boolean;
   begin
      Test_Before_Up (Internal_Loopback);
      Test_Link_Up (Link_Up);
      if Link_Up then
         Test_Each_Class;
         Test_Priority;
         Test_Back_Pressure;
         Test_Fault_And_Reset (Internal_Loopback);
      else
         Put_Line ("Link never came Up: data tests skipped");
      end if;
      Put_Stats;
      Check_Stats;
      Verdict;
   end Run;

end Link_Tests;
