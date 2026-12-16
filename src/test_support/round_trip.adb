with Interfaces;        use Interfaces;
with QOLink.Driver;
with QOLink.Protocol;   use QOLink.Protocol;
with QOLink.Types;      use QOLink.Types;
with Round_Trip_Format; use Round_Trip_Format;
with Link_Session;      use Link_Session;
with Test_Console;      use Test_Console;

package body Round_Trip is

   package Driver renames QOLink.Driver;

   Echoes_Sent    : Unsigned_32 := 0;
   Echoes_Failed  : Unsigned_32 := 0;

   ---------------------------------------------------------------------------
   --  Min / average / max of a series of tick values
   ---------------------------------------------------------------------------
   type Figures is record
      Count : Unsigned_32 := 0;
      Min   : Unsigned_64 := Unsigned_64'Last;
      Max   : Unsigned_64 := 0;
      Sum   : Unsigned_64 := 0;
   end record;

   procedure Add (F : in out Figures; Ticks : Unsigned_64) is
   begin
      F.Count := F.Count + 1;
      F.Sum   := F.Sum + Ticks;
      F.Min   := Unsigned_64'Min (F.Min, Ticks);
      F.Max   := Unsigned_64'Max (F.Max, Ticks);
   end Add;

   procedure Put_Figures (Label : String; F : Figures) is
   begin
      Put ("    ");
      Put (Label);
      if F.Count = 0 then
         Put_Line (" -");
         return;
      end if;
      Put (" min ");
      Put_Us (F.Min);
      Put (", avg ");
      Put_Us (F.Sum / Unsigned_64 (F.Count));
      Put (", max ");
      Put_Us (F.Max);
      Put_Line ("");
   end Put_Figures;

   type Class_Result is record
      OK            : Unsigned_32 := 0;
      Timeouts      : Unsigned_32 := 0;
      Late          : Unsigned_32 := 0;   --  echo of an earlier round
      Bad           : Unsigned_32 := 0;   --  corrupted or unknown frame
      Send_Failures : Unsigned_32 := 0;
      Round_Trip    : Figures;
      A_To_B        : Figures;
      B_To_A        : Figures;
   end record;

   --  Echo a ping back on its own class.
   procedure Answer (Ping : RX_Frame) is
      Result : Send_Result;
   begin
      Echoes_Sent := Echoes_Sent + 1;
      Send_Retry
        (Ping.Class,
         Make_Echo (Ping.Data, Ping.Latency, Echoes_Sent),
         Result);
      if Result /= OK then
         Echoes_Failed := Echoes_Failed + 1;
      end if;
   end Answer;

   ---------------------------------------------------------------------------
   --  Ping side
   ---------------------------------------------------------------------------
   procedure Ping_Once
     (Class : Data_Class; Round : Unsigned_32; R : in out Class_Result)
   is
      Sent_At   : Unsigned_64;
      Sent      : Send_Result;
      Frame     : RX_Frame;
      Got       : Receive_Result;
      Recovered : Boolean;
   begin
      Driver.Poll;
      Recover_If_Needed (Recovered);

      Sent_At := Now;
      Send_Retry (Class, Make_Ping (Class, Round, Sent_At), Sent);
      if Sent /= OK then
         R.Send_Failures := R.Send_Failures + 1;
         return;
      end if;

      loop
         Driver.Receive_Next (Frame, Got);
         if Got = OK then
            if Is_Ping (Frame.Data) then
               Answer (Frame);                 --  loopback, or a pinging partner
            elsif Is_Echo_Of (Frame.Data, Class, Round) then
               Add (R.Round_Trip, Now - Sent_At);
               --  Figures hold CPU ticks; link latencies are 80 ns ticks.
               Add (R.A_To_B, Unsigned_64 (Latency_In_Of (Frame.Data))
                                * Link_Tick_CPU_Ticks);
               Add (R.B_To_A, Unsigned_64 (Frame.Latency)
                                * Link_Tick_CPU_Ticks);
               R.OK := R.OK + 1;
               return;
            elsif Is_Echo (Frame.Data)
              and then (Frame.Class /= Class
                        or else Round_Of (Frame.Data) /= Round)
            then
               R.Late := R.Late + 1;
            else
               R.Bad := R.Bad + 1;
            end if;
         end if;
         exit when Elapsed_Ms (Sent_At) >= Unsigned_64 (Class_Timeout_Ms (Class));
      end loop;
      R.Timeouts := R.Timeouts + 1;
   end Ping_Once;

   procedure Put_Result (Class : Data_Class; R : Class_Result) is
   begin
      Put ("  ");
      Put (Class);
      Put (": ");
      Put_Dec (R.OK);
      Put ("/");
      Put_Dec (Unsigned_32'(Rounds_Per_Class));
      Put (" OK, timeouts ");
      Put_Dec (R.Timeouts);
      Put (", late ");
      Put_Dec (R.Late);
      Put (", bad ");
      Put_Dec (R.Bad);
      Put (", send failures ");
      Put_Dec (R.Send_Failures);
      Put_Line ("");
      Put_Figures ("round trip", R.Round_Trip);
      Put_Figures ("A -> B    ", R.A_To_B);
      Put_Figures ("B -> A    ", R.B_To_A);
   end Put_Result;

   --------------
   -- Run_Ping --
   --------------

   procedure Run_Ping (Loopback : Boolean) is
      Results : array (Data_Class) of Class_Result;
   begin
      Driver.Initialize (Loopback => Loopback);
      Put_Line ("Bringing the link up");
      Bring_Up;

      for C in reverse Data_Class loop          --  High, Medium, Low
         Put ("Pinging ");
         Put (C);
         Put_Line ("");
         for Round in 1 .. Unsigned_32'(Rounds_Per_Class) loop
            Ping_Once (C, Round, Results (C));
         end loop;
         Put_Result (C, Results (C));
      end loop;

      Put_Line ("Summary");
      for C in reverse Data_Class loop
         Put_Result (C, Results (C));
         Check ("not every ping answered on", C,
                Results (C).OK = Rounds_Per_Class);
         Check ("corrupted frames on", C, Results (C).Bad = 0);
      end loop;
      Put_Value ("echoes sent by this board:", Echoes_Sent);
      Put_Value ("link resets:", Resets);
      Check ("echo send failures", Echoes_Failed = 0);
      Put_Stats;
      Verdict;
   end Run_Ping;

   --------------
   -- Run_Echo --
   --------------

   procedure Run_Echo is
      Frame       : RX_Frame;
      Got         : Receive_Result;
      Unexpected  : Unsigned_32 := 0;
      Last_Report : Unsigned_64;
      Started     : Unsigned_64;
      Recovered   : Boolean;
      Stats       : Driver_Stats;
   begin
      Driver.Initialize (Loopback => False);
      Put_Line ("Bringing the link up");
      Bring_Up;
      Put_Line ("Echoing every ping; status every 5 s");
      Started     := Now;
      Last_Report := Started;

      loop
         Driver.Poll;
         Recover_If_Needed (Recovered);

         loop
            Driver.Receive_Next (Frame, Got);
            exit when Got /= OK;
            if Is_Ping (Frame.Data) then
               Answer (Frame);
            else
               Unexpected := Unexpected + 1;
            end if;
         end loop;

         if Elapsed_Ms (Last_Report) >= Report_Every_Ms then
            Last_Report := Now;
            Driver.Get_Stats (Stats);
            Put ("  t=");
            Put_Dec (Elapsed_Ms (Started) / 1_000);
            Put ("s echoes ");
            Put_Dec (Echoes_Sent);
            Put (" (H/M/L received ");
            Put_Dec (Stats.Received (High));
            Put ("/");
            Put_Dec (Stats.Received (Medium));
            Put ("/");
            Put_Dec (Stats.Received (Low));
            Put ("), failed ");
            Put_Dec (Echoes_Failed);
            Put (", unexpected ");
            Put_Dec (Unexpected);
            Put (", CRC errors ");
            Put_Dec (Unsigned_32 (Stats.CRC_Errors));
            Put (", resets ");
            Put_Dec (Resets);
            Put_Line ("");
         end if;
      end loop;
   end Run_Echo;

end Round_Trip;
