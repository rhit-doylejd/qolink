--  QOLink.Protocol: the rules of the link, as pure logic (ADR-0007).
--
--  This package never touches hardware. The driver reads LINK_STATUS and
--  the RX registers (ADR-0008), hands the values in here, and acts on what
--  comes back. Because it is pure, GNATprove can prove it completely:
--
--    Silver: no run-time errors (overflow, range, index).
--    Gold:   the contracts below always hold, e.g. a send is only allowed
--            when the link is Up, and Fault is only left through a reset.
--
--  Credits are owned by the gateware (ADR-0006), so they are not here.

with Interfaces;

package QOLink.Protocol
  with SPARK_Mode
is

   use type Interfaces.Unsigned_64;

   ---------------------------------------------------------------------------
   --  Traffic classes (ADR-0005). Control (11) is used only by the gateware.
   ---------------------------------------------------------------------------
   type Data_Class is (Low, Medium, High);
   for Data_Class use (Low => 2#00#, Medium => 2#01#, High => 2#10#);

   --  Buffer depths in frames (spec v1, "Arbitration Layer").
   type Slot_Counts is array (Data_Class) of Positive;

   Send_Slots    : constant Slot_Counts := [Low => 64, Medium => 16, High => 16];
   Receive_Slots : constant Slot_Counts := [Low => 16, Medium => 16, High => 32];

   ---------------------------------------------------------------------------
   --  Link state machine (ADR-0007)
   ---------------------------------------------------------------------------
   type Link_State is (Down, Waiting_For_Partner, Up, Fault);

   Initial_State : constant Link_State := Down;

   --  Raw facts reported by the gateware in LINK_STATUS, plus the error
   --  threshold decision, which the driver makes from ERROR_COUNTS.
   type Link_Status is record
      Signal_Detected : Boolean;   --  valid Manchester signal on RX
      Partner_Seen    : Boolean;   --  first credit frame received
      Line_Delay_Valid : Boolean;  --  line delay measured (spec v1)
      Credit_Timeout  : Boolean;   --  no credits for too long
      Error_Threshold : Boolean;   --  too many CRC errors / aborted frames
   end record;

   type Link_Event is
     (Signal_Detected,   --  signal present, partner not ready yet
      Partner_Ready,     --  partner seen and line delay measured
      Signal_Lost,
      Error_Threshold,
      Credit_Timeout,
      Link_Reset);       --  issued by the driver, never derived from status

   --  Turn one LINK_STATUS reading into one event. Faults take priority.
   function To_Event (Status : Link_Status) return Link_Event
   with
     Post =>
       (if not Status.Signal_Detected then To_Event'Result = Signal_Lost)
       and then To_Event'Result /= Link_Reset
       and then
         (if To_Event'Result = Partner_Ready
          then Status.Signal_Detected
               and Status.Partner_Seen
               and Status.Line_Delay_Valid
               and not Status.Credit_Timeout
               and not Status.Error_Threshold);

   --  The transition function. Every state handles every event.
   function Next (State : Link_State; Event : Link_Event) return Link_State
   with
     Post =>
       --  A reset always returns the link to Down.
       (if Event = Link_Reset then Next'Result = Down)

       --  Fault is left only through a reset.
       and then
         (if State = Fault and Event /= Link_Reset then Next'Result = Fault)

       --  The only way into Up is from Waiting_For_Partner, once the
       --  partner is ready.
       and then
         (if Next'Result = Up and State /= Up
          then State = Waiting_For_Partner and Event = Partner_Ready)

       --  Losing the signal never leaves the link Up.
       and then (if Event = Signal_Lost then Next'Result /= Up);

   --  Apply one LINK_STATUS reading to the current state.
   procedure Update (State : in out Link_State; Status : Link_Status)
   with Post => State = Next (State'Old, To_Event (Status));

   --  Driver-issued link reset (also write LINK_CTRL[1] in hardware).
   procedure Reset (State : out Link_State)
   with Post => State = Down;

   ---------------------------------------------------------------------------
   --  Send rules
   ---------------------------------------------------------------------------
   type Send_Result is (OK, Link_Down, Not_Ready, Link_Fault, No_Room);

   --  Decide whether a frame may be committed right now. TX_FIFO_Full is the
   --  class's bit from TX_STATUS.
   function Check_Send
     (State : Link_State; TX_FIFO_Full : Boolean) return Send_Result
   with
     Post =>
       --  A send is allowed exactly when the link is Up and there is room.
       (Check_Send'Result = OK) = (State = Up and not TX_FIFO_Full)
       and then (if State = Down then Check_Send'Result = Link_Down)
       and then
         (if State = Waiting_For_Partner then Check_Send'Result = Not_Ready)
       and then (if State = Fault then Check_Send'Result = Link_Fault)
       and then
         (if State = Up and TX_FIFO_Full then Check_Send'Result = No_Room);

   ---------------------------------------------------------------------------
   --  Per-class sequence checking (ADR-0005: 6 bits, counted per class)
   ---------------------------------------------------------------------------
   type Sequence_Number is mod 2 ** 6;

   subtype Missed_Count is Natural range 0 .. Sequence_Number'Modulus - 1;

   --  Next sequence number expected for each class. Starts at 0 after reset,
   --  matching the framer (the framer's counters also reset on link reset).
   type Sequence_Tracker is array (Data_Class) of Sequence_Number;

   Initial_Tracker : constant Sequence_Tracker := [others => 0];

   --  Record a received frame's sequence number. Missed is how many frames
   --  of that class were skipped since the last one (0 = none lost).
   --  Sequence_Error is set when the gap is at least the class's receive
   --  slots: credits never allow more frames than that in flight, so the
   --  sequence itself is wrong (ADR-0010). Receive_Slots stays below the
   --  64-value sequence space. The frame is accepted and the tracker
   --  resyncs.
   procedure Check_Sequence
     (Tracker        : in out Sequence_Tracker;
      Class          : Data_Class;
      Received       : Sequence_Number;
      Missed         : out Missed_Count;
      Sequence_Error : out Boolean)
   with
     Post =>
       Missed = Natural (Received - Tracker'Old (Class))
       and then Sequence_Error = (Missed >= Receive_Slots (Class))
       and then Tracker (Class) = Received + 1
       and then
         (for all C in Data_Class =>
            (if C /= Class then Tracker (C) = Tracker'Old (C)));

   ---------------------------------------------------------------------------
   --  Error threshold (ADR-0010)
   --
   --  ERROR_COUNTS holds two free-running 16-bit counters. The link faults
   --  when they grow by Error_Limit or more within one window. The
   --  window restarts every Error_Window_Ticks, measured on the CPU timer.
   ---------------------------------------------------------------------------
   type Error_Count is mod 2 ** 16;

   subtype Time_Ticks is Interfaces.Unsigned_64;   --  CPU clock cycles

   Error_Limit        : constant := 8;
   Error_Window_Ticks : constant := 10_000_000;     --  100 ms at 100 MHz

   type Error_Window is record
      Start        : Time_Ticks  := 0;
      Base_CRC     : Error_Count := 0;
      Base_Aborted : Error_Count := 0;
   end record;

   --  Errors counted since the window started. Modular subtraction keeps
   --  this correct when a 16-bit hardware counter wraps.
   function Errors_In_Window
     (W : Error_Window; CRC, Aborted : Error_Count) return Natural
   is (Natural (CRC - W.Base_CRC) + Natural (Aborted - W.Base_Aborted));

   --  Start a fresh window at the current counter values.
   procedure Start_Window
     (W : out Error_Window; Now : Time_Ticks; CRC, Aborted : Error_Count)
   with
     Post => W = (Start => Now, Base_CRC => CRC, Base_Aborted => Aborted);

   --  Check the counters against the window, then restart the window if it
   --  has run its full length.
   procedure Check_Errors
     (W        : in out Error_Window;
      Now      : Time_Ticks;
      CRC      : Error_Count;
      Aborted  : Error_Count;
      Exceeded : out Boolean)
   with
     Post =>
       Exceeded =
         (Errors_In_Window (W'Old, CRC, Aborted) >= Error_Limit)
       and then
         (if Now - W'Old.Start >= Error_Window_Ticks
          then W = (Start => Now, Base_CRC => CRC, Base_Aborted => Aborted)
          else W = W'Old);

end QOLink.Protocol;
