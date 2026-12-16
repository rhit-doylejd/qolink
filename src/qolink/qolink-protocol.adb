package body QOLink.Protocol
  with SPARK_Mode
is

   --------------
   -- To_Event --
   --------------

   function To_Event (Status : Link_Status) return Link_Event is
   begin
      if not Status.Signal_Detected then
         return Signal_Lost;
      elsif Status.Error_Threshold then
         return Error_Threshold;
      elsif Status.Credit_Timeout then
         return Credit_Timeout;
      elsif Status.Partner_Seen and Status.Line_Delay_Valid then
         return Partner_Ready;
      else
         return Signal_Detected;
      end if;
   end To_Event;

   ----------
   -- Next --
   ----------

   --  Transition table from ADR-0007. Events not listed for a state leave
   --  it unchanged. The compiler rejects this case statement if any state
   --  or event is missing, so the table is always complete.

   function Next (State : Link_State; Event : Link_Event) return Link_State is
   begin
      if Event = Link_Reset then
         return Down;
      end if;

      case State is
         when Down =>
            case Event is
               when Signal_Detected | Partner_Ready =>
                  return Waiting_For_Partner;
               when Signal_Lost | Error_Threshold | Credit_Timeout
                  | Link_Reset =>
                  return Down;
            end case;

         when Waiting_For_Partner =>
            case Event is
               when Partner_Ready =>
                  return Up;
               when Signal_Lost | Link_Reset =>
                  return Down;
               when Signal_Detected | Error_Threshold | Credit_Timeout =>
                  return Waiting_For_Partner;
            end case;

         when Up =>
            case Event is
               when Signal_Lost | Error_Threshold | Credit_Timeout =>
                  return Fault;
               when Link_Reset =>
                  return Down;
               when Signal_Detected | Partner_Ready =>
                  return Up;
            end case;

         when Fault =>
            return Fault;
      end case;
   end Next;

   ------------
   -- Update --
   ------------

   procedure Update (State : in out Link_State; Status : Link_Status) is
   begin
      State := Next (State, To_Event (Status));
   end Update;

   -----------
   -- Reset --
   -----------

   procedure Reset (State : out Link_State) is
   begin
      State := Next (Initial_State, Link_Reset);
   end Reset;

   ----------------
   -- Check_Send --
   ----------------

   function Check_Send
     (State : Link_State; TX_FIFO_Full : Boolean) return Send_Result is
   begin
      case State is
         when Down =>
            return Link_Down;
         when Waiting_For_Partner =>
            return Not_Ready;
         when Fault =>
            return Link_Fault;
         when Up =>
            if TX_FIFO_Full then
               return No_Room;
            else
               return OK;
            end if;
      end case;
   end Check_Send;

   --------------------
   -- Check_Sequence --
   --------------------

   procedure Check_Sequence
     (Tracker        : in out Sequence_Tracker;
      Class          : Data_Class;
      Received       : Sequence_Number;
      Missed         : out Missed_Count;
      Sequence_Error : out Boolean) is
   begin
      --  Modular subtraction wraps correctly at 63 -> 0.
      Missed := Natural (Received - Tracker (Class));
      Sequence_Error := Missed >= Receive_Slots (Class);
      Tracker (Class) := Received + 1;
   end Check_Sequence;

   ------------------
   -- Start_Window --
   ------------------

   procedure Start_Window
     (W : out Error_Window; Now : Time_Ticks; CRC, Aborted : Error_Count) is
   begin
      W := (Start => Now, Base_CRC => CRC, Base_Aborted => Aborted);
   end Start_Window;

   ------------------
   -- Check_Errors --
   ------------------

   procedure Check_Errors
     (W        : in out Error_Window;
      Now      : Time_Ticks;
      CRC      : Error_Count;
      Aborted  : Error_Count;
      Exceeded : out Boolean) is
   begin
      Exceeded := Errors_In_Window (W, CRC, Aborted) >= Error_Limit;

      --  Unsigned subtraction: correct even if the 64-bit timer wraps.
      if Now - W.Start >= Error_Window_Ticks then
         Start_Window (W, Now, CRC, Aborted);
      end if;
   end Check_Errors;

end QOLink.Protocol;
