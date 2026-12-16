with Interfaces;       use Interfaces;
with NEORV32.MTime;
with QOLink.Registers; use QOLink.Registers;

package body QOLink.Driver
  with SPARK_Mode,
       Refined_State =>
         (Driver_State => (Current, Loopback_Mode, Tracker, Window, Counters))
is

   Current       : Link_State       := Initial_State;
   Loopback_Mode : Boolean          := False;
   Tracker       : Sequence_Tracker := Initial_Tracker;
   Window        : Error_Window     := (others => <>);
   Counters      : Driver_Stats     := (others => <>);

   function State return Link_State is (Current)
   with Refined_Global => Current;

   function Loopback_Enabled return Boolean is (Loopback_Mode)
   with Refined_Global => Loopback_Mode;

   ---------------------------------------------------------------------------
   --  Per-class bits of the status registers
   ---------------------------------------------------------------------------
   function TX_Full (S : TX_Status_Fields; Class : Data_Class) return Boolean
   is (case Class is
          when Low    => S.Full_Low,
          when Medium => S.Full_Medium,
          when High   => S.Full_High);

   function Credits (S : TX_Status_Fields; Class : Data_Class)
     return Credit_Count
   is (case Class is
          when Low    => S.Credits_Low,
          when Medium => S.Credits_Medium,
          when High   => S.Credits_High);

   function RX_Waiting (S : RX_Status_Fields; Class : Data_Class)
     return Boolean
   is (case Class is
          when Low    => S.Waiting_Low,
          when Medium => S.Waiting_Medium,
          when High   => S.Waiting_High);

   function Any_Waiting (S : RX_Status_Fields) return Boolean is
     (S.Waiting_Low or S.Waiting_Medium or S.Waiting_High);

   ---------------------------------------------------------------------------
   --  Register writes
   ---------------------------------------------------------------------------

   --  Write RX_POP. Only call when RX_STATUS shows a frame for Class.
   procedure Pop (Class : Data_Class)
   with
     Global => (In_Out => Regs)
   is
   begin
      Regs.RX_Pop :=
        Register_Word
          (To_Word (Class_Select_Fields'(Class    => To_Field (Class),
                                         Reserved => 0)));
   end Pop;
   procedure Write_Link_Ctrl (Reset : Boolean)
   with
     Global => (Input => Loopback_Mode, In_Out => Regs)
   is
   begin
      Regs.Link_Ctrl :=
        Register_Word
          (To_Word (Link_Ctrl_Fields'(Loopback => Loopback_Mode,
                                      Reset    => Reset,
                                      Reserved => 0)));
   end Write_Link_Ctrl;

   --  Start the error window at the current counter values, so errors from
   --  before a reset are not held against the new link.
   procedure Restart_Error_Window
   with
     Global => (Input  => (Regs, NEORV32.MTime.Timer),
                Output => Window)
   is
      Raw    : constant Unsigned_32 := Unsigned_32 (Regs.Error_Counts);
      Now    : constant Time_Ticks  := NEORV32.MTime.Clock;
      Errors : constant Error_Counts_Fields := To_Fields (Raw);
   begin
      Start_Window (Window, Now, Errors.CRC_Errors, Errors.Aborted_Frames);
   end Restart_Error_Window;

   ----------------
   -- Reset_Link --
   ----------------

   --  Pop and drop every frame still waiting. Used on reset: frames from
   --  the old session would carry sequence numbers from before the reset.
   --  Bounded, in case the partner keeps sending while we drain.
   procedure Flush_RX
   with
     Global => (In_Out => (Regs, Counters))
   is
      Max_Pops : constant := 4 * 16;    --  every slot of every class, + 16
      Raw      : Unsigned_32;
      Status   : RX_Status_Fields;
   begin
      for Attempt in 1 .. Max_Pops loop
         Raw    := Unsigned_32 (Regs.RX_Status);
         Status := To_Fields (Raw);
         exit when not Any_Waiting (Status);

         for C in Data_Class loop
            if RX_Waiting (Status, C) then
               Pop (C);
               Counters.Discarded := Counters.Discarded + 1;
            end if;
         end loop;
      end loop;
   end Flush_RX;

   procedure Reset_Link is
   begin
      Write_Link_Ctrl (Reset => True);   --  self-clearing in the gateware
      Flush_RX;
      Protocol.Reset (Current);
      Tracker := Initial_Tracker;        --  the framer restarts at 0 too
      Restart_Error_Window;
   end Reset_Link;

   ----------------
   -- Initialize --
   ----------------

   procedure Initialize (Loopback : Boolean) is
   begin
      Loopback_Mode := Loopback;
      Counters := (others => <>);
      Reset_Link;
   end Initialize;

   ------------------
   -- Set_Loopback --
   ------------------

   procedure Set_Loopback (Enabled : Boolean) is
   begin
      Loopback_Mode := Enabled;
      Write_Link_Ctrl (Reset => False);
   end Set_Loopback;

   ----------
   -- Poll --
   ----------

   procedure Poll is
      Raw_Status : constant Unsigned_32 := Unsigned_32 (Regs.Link_Status);
      Raw_Errors : constant Unsigned_32 := Unsigned_32 (Regs.Error_Counts);
      Now        : constant Time_Ticks  := NEORV32.MTime.Clock;

      Link   : constant Link_Status_Fields  := To_Fields (Raw_Status);
      Errors : constant Error_Counts_Fields := To_Fields (Raw_Errors);
      Too_Many_Errors : Boolean;
   begin
      Check_Errors
        (Window, Now, Errors.CRC_Errors, Errors.Aborted_Frames,
         Too_Many_Errors);

      Protocol.Update
        (Current,
         (Signal_Detected => Link.Signal_Detected,
          Partner_Seen    => Link.Partner_Seen,
          Line_Delay_Valid => Link.Line_Delay_Valid,
          Credit_Timeout  => Link.Credit_Timeout,
          Error_Threshold => Too_Many_Errors));
   end Poll;

   ----------
   -- Send --
   ----------

   procedure Send
     (Class  : Data_Class;
      Data   : Payload;
      Result : out Send_Result)
   is
      Raw_Status : constant Unsigned_32 := Unsigned_32 (Regs.TX_Status);
      Status     : constant TX_Status_Fields := To_Fields (Raw_Status);
   begin
      Result := Check_Send (Current, TX_Full (Status, Class));
      if Result /= OK then
         return;
      end if;

      declare
         Words : constant Payload_Words := To_Words (Data);
      begin
         for W in Word_Index loop
            Regs.TX_Payload (W) := Register_Word (Words (W));
         end loop;
      end;

      Regs.TX_Commit :=
        Register_Word
          (To_Word (Class_Select_Fields'(Class    => To_Field (Class),
                                         Reserved => 0)));

      Counters.Sent (Class) := Counters.Sent (Class) + 1;
   end Send;

   -------------
   -- Receive --
   -------------

   procedure Receive
     (Class  : Data_Class;
      Frame  : out RX_Frame;
      Result : out Receive_Result)
   is
      Raw_Status : constant Unsigned_32 := Unsigned_32 (Regs.RX_Status);
      Status     : constant RX_Status_Fields := To_Fields (Raw_Status);

      Words          : Payload_Words;
      Raw_Meta       : Unsigned_32;
      Latency        : Unsigned_32;
      Direct_Latency : Unsigned_32;
      Missed         : Missed_Count;
      Sequence_Error : Boolean;
   begin
      Frame := (others => <>);

      if not RX_Waiting (Status, Class) then
         Result := Empty;
         return;
      end if;

      --  Pop: the gateware latches the front frame into the RX view
      --  registers and frees its slot, which returns a credit (ADR-0006).
      Pop (Class);

      for W in Word_Index loop
         Words (W) := Unsigned_32 (Regs.RX_Payload (W));
      end loop;
      Raw_Meta       := Unsigned_32 (Regs.RX_Meta);
      Latency        := Unsigned_32 (Regs.RX_Latency);
      Direct_Latency := Unsigned_32 (Regs.RX_Direct_Latency);

      declare
         Meta : constant RX_Meta_Fields := To_Fields (Raw_Meta);
      begin
         if Meta.Class /= To_Field (Class) then
            Counters.Hardware_Errors := Counters.Hardware_Errors + 1;
            Result := Hardware_Error;
            return;
         end if;

         Check_Sequence
           (Tracker, Class, Meta.Sequence, Missed, Sequence_Error);

         Frame :=
           (Class          => Class,
            Sequence       => Meta.Sequence,
            Data           => To_Payload (Words),
            Latency        => Latency,
            Direct_Latency => Direct_Latency,
            Missed         => Missed,
            Sequence_Error => Sequence_Error);
      end;

      Counters.Received (Class) := Counters.Received (Class) + 1;
      Counters.Missed (Class) :=
        Counters.Missed (Class) + Unsigned_32 (Missed);
      if Sequence_Error then
         Counters.Sequence_Errors (Class) :=
           Counters.Sequence_Errors (Class) + 1;
      end if;

      Counters.Latency_Sum (Class) :=
        Counters.Latency_Sum (Class) + Unsigned_64 (Latency);
      if Latency < Counters.Latency_Min (Class) then
         Counters.Latency_Min (Class) := Latency;
      end if;
      if Latency > Counters.Latency_Max (Class) then
         Counters.Latency_Max (Class) := Latency;
      end if;

      Result := OK;
   end Receive;

   ------------------
   -- Receive_Next --
   ------------------

   procedure Receive_Next
     (Frame  : out RX_Frame;
      Result : out Receive_Result)
   is
      Raw    : constant Unsigned_32 := Unsigned_32 (Regs.RX_Status);
      Status : constant RX_Status_Fields := To_Fields (Raw);
   begin
      if Status.Waiting_High then
         Receive (High, Frame, Result);
      elsif Status.Waiting_Medium then
         Receive (Medium, Frame, Result);
      elsif Status.Waiting_Low then
         Receive (Low, Frame, Result);
      else
         Frame  := (others => <>);
         Result := Empty;
      end if;
   end Receive_Next;

   -------------------
   -- Wait_Until_Up --
   -------------------

   procedure Wait_Until_Up (Timeout_Ms : Natural; Link_Up : out Boolean) is
      Start   : constant Time_Ticks := NEORV32.MTime.Clock;
      Timeout : constant Time_Ticks :=
        Time_Ticks (Timeout_Ms) * NEORV32.MTime.Ticks_Per_Millisecond;
      Now     : Time_Ticks;
   begin
      loop
         Poll;
         exit when Current in Up | Fault;
         Now := NEORV32.MTime.Clock;
         exit when Now - Start >= Timeout;
      end loop;
      Link_Up := Current = Up;
   end Wait_Until_Up;

   ---------------
   -- Get_Stats --
   ---------------

   procedure Get_Stats (Stats : out Driver_Stats) is
      Raw_TX     : constant Unsigned_32 := Unsigned_32 (Regs.TX_Status);
      Raw_Errors : constant Unsigned_32 := Unsigned_32 (Regs.Error_Counts);
      Raw_Delay  : constant Unsigned_32 := Unsigned_32 (Regs.Line_Delay);

      TX     : constant TX_Status_Fields    := To_Fields (Raw_TX);
      Errors : constant Error_Counts_Fields := To_Fields (Raw_Errors);
   begin
      Stats := Counters;
      for C in Data_Class loop
         Stats.Credits (C) := Credits (TX, C);
      end loop;
      Stats.CRC_Errors     := Errors.CRC_Errors;
      Stats.Aborted_Frames := Errors.Aborted_Frames;
      Stats.Line_Delay     := Raw_Delay;
   end Get_Stats;

end QOLink.Driver;
