--  QOLink.Driver: the flight-software interface to the QOLink gateware.
--
--  Single-threaded and polled (no interrupts, no tasks). Typical use:
--
--     Driver.Initialize (Loopback => False);
--     Driver.Wait_Until_Up (Timeout_Ms => 100, Link_Up => Ok);
--     loop
--        Driver.Poll;                               --  every few ms
--        Driver.Send (High, Data, Result);          --  never blocks
--        Driver.Receive (Low, Frame, Got);          --  never blocks
--     end loop;
--
--  The link state machine is QOLink.Protocol (ADR-0007); this package reads
--  the registers (ADR-0008), feeds the state machine, and only touches the
--  data path when the state machine allows it. Policies are in ADR-0010.
--
--  Guarantees proved by GNATprove (see the contracts below):
--  *  Send returns OK only when the link is Up; in every other state it
--     returns the Protocol.Check_Send status and writes no TX register.
--  *  Send and Receive never change the link state.
--  *  Fault is left only through Reset_Link or Initialize.
--  *  No run-time errors anywhere in the driver.
--
--  A correct driver never causes a bus error: Send checks the TX FIFO full
--  bit before TX_COMMIT, and Receive checks RX_STATUS before RX_POP.

with QOLink.Protocol; use QOLink.Protocol;
with QOLink.Types;    use QOLink.Types;

package QOLink.Driver
  with SPARK_Mode,
       Abstract_State => Driver_State,
       Initializes    => Driver_State
is

   --  Lets postconditions compare against State'Old inside if-expressions.
   pragma Unevaluated_Use_Of_Old (Allow);

   --  Link state as of the last Poll, Initialize or Reset_Link.
   function State return Link_State
   with Global => Driver_State;

   --  Whether internal loopback (LINK_CTRL[0], ADR-0009) is selected.
   function Loopback_Enabled return Boolean
   with Global => Driver_State;

   --  Select loopback, reset the link and clear all statistics.
   procedure Initialize (Loopback : Boolean)
   with Post => State = Down and Loopback_Enabled = Loopback;

   --  Change LINK_CTRL[0] without resetting the link. Switching a running
   --  link away from its partner makes the next Poll see Signal_Lost.
   procedure Set_Loopback (Enabled : Boolean)
   with Post => State = State'Old and Loopback_Enabled = Enabled;

   --  Driver-issued link reset (LINK_CTRL[1]). The only way out of Fault.
   --  Also discards frames still waiting from before the reset (counted in
   --  Driver_Stats.Discarded), and restarts per-class sequence checking and
   --  the error window.
   procedure Reset_Link
   with
     Post => State = Down and Loopback_Enabled = Loopback_Enabled'Old;

   --  Read LINK_STATUS and ERROR_COUNTS and advance the link state machine.
   --  Call regularly; the state only changes here.
   procedure Poll
   with
     Post =>
       Loopback_Enabled = Loopback_Enabled'Old
       and then (if State'Old = Fault then State = Fault)
       and then
         (if State = Up and State'Old /= Up
          then State'Old = Waiting_For_Partner);

   --  Queue one 32-byte frame on Class. Returns at once:
   --    OK          frame committed to the TX FIFO
   --    No_Room     link Up but the class's TX FIFO is full; retry later
   --    Link_Down / Not_Ready / Link_Fault   link not Up; nothing written
   procedure Send
     (Class  : Data_Class;
      Data   : Payload;
      Result : out Send_Result)
   with
     Post =>
       State = State'Old
       and then Loopback_Enabled = Loopback_Enabled'Old
       and then (if Result = OK then State = Up)
       and then (if State = Down then Result = Link_Down)
       and then (if State = Waiting_For_Partner then Result = Not_Ready)
       and then (if State = Fault then Result = Link_Fault)
       and then (if State = Up then Result in OK | No_Room);

   --  Take the oldest frame of Class, if there is one. Works in every link
   --  state, so frames that arrived before a fault can still be drained.
   procedure Receive
     (Class  : Data_Class;
      Frame  : out RX_Frame;
      Result : out Receive_Result)
   with
     Post =>
       State = State'Old
       and then Loopback_Enabled = Loopback_Enabled'Old
       and then (if Result = OK then Frame.Class = Class);

   --  Take the oldest frame of the highest-priority class that has one
   --  waiting (High, then Medium, then Low). Empty if no class has a frame.
   procedure Receive_Next
     (Frame  : out RX_Frame;
      Result : out Receive_Result)
   with
     Post =>
       State = State'Old
       and then Loopback_Enabled = Loopback_Enabled'Old;

   --  Poll until the link is Up, it faults, or Timeout_Ms passes.
   procedure Wait_Until_Up (Timeout_Ms : Natural; Link_Up : out Boolean)
   with
     Post =>
       Link_Up = (State = Up)
       and then Loopback_Enabled = Loopback_Enabled'Old;

   --  Driver counters plus live credit, error and line-delay values.
   procedure Get_Stats (Stats : out Driver_Stats);

end QOLink.Driver;
