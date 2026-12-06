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

package QOLink.Protocol
  with SPARK_Mode
is

   ---------------------------------------------------------------------------
   --  Traffic classes (ADR-0005). Control (11) is used only by the gateware.
   ---------------------------------------------------------------------------
   type Data_Class is (Low, Medium, High);
   for Data_Class use (Low => 2#00#, Medium => 2#01#, High => 2#10#);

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
      D_Wire_Valid    : Boolean;   --  round-trip echo measured
      Credit_Timeout  : Boolean;   --  no credits for too long
      Error_Threshold : Boolean;   --  too many CRC errors / aborted frames
   end record;

   type Link_Event is
     (Signal_Detected,   --  signal present, partner not ready yet
      Partner_Ready,     --  partner seen and D_wire measured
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
               and Status.D_Wire_Valid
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
       and then (if State = Fault then Check_Send'Result = Link_Fault);

   ---------------------------------------------------------------------------
   --  Per-class sequence checking (ADR-0005: 6 bits, counted per class)
   ---------------------------------------------------------------------------
   type Sequence_Number is mod 2 ** 6;

   subtype Missed_Count is Natural range 0 .. Sequence_Number'Modulus - 1;

   --  Next sequence number expected for each class. Starts at 0 after reset,
   --  matching the framer.
   type Sequence_Tracker is array (Data_Class) of Sequence_Number;

   Initial_Tracker : constant Sequence_Tracker := (others => 0);

   --  Record a received frame's sequence number. Missed is how many frames
   --  of that class were skipped since the last one (0 = none lost).
   --  The credit window (16, ADR-0006) is smaller than the sequence space
   --  (64), so a gap of 16 or more indicates an error, not just loss.
   procedure Check_Sequence
     (Tracker  : in out Sequence_Tracker;
      Class    : Data_Class;
      Received : Sequence_Number;
      Missed   : out Missed_Count)
   with
     Post =>
       Missed = Natural (Received - Tracker'Old (Class))
       and then Tracker (Class) = Received + 1
       and then
         (for all C in Data_Class =>
            (if C /= Class then Tracker (C) = Tracker'Old (C)));

end QOLink.Protocol;
