with Interfaces;      use Interfaces;
with NEORV32;
with NEORV32.MTime;
with NEORV32.UART0;
with QOLink.Driver;
with QOLink.Messages; use QOLink.Messages;
with QOLink.Protocol; use QOLink.Protocol;
with QOLink.Types;    use QOLink.Types;
with Link_Session;    use Link_Session;
with Test_Console;    use Test_Console;

package body Message_Demo is

   package Driver renames QOLink.Driver;

   --  One reassembly per class: fragments of a message stay on one class.
   Assemblies : array (Data_Class) of Assembly := [others => Empty_Assembly];

   ---------------------------------------------------------------------------
   --  Table layout, kept within 80 columns:
   --   Priority  Message                             Result    Latency
   ---------------------------------------------------------------------------
   Priority_Width : constant := 8;
   Message_Width  : constant := 34;
   Result_Width   : constant := 8;
   Text_Shown     : constant := 18;   --  characters of the typed text shown

   procedure Put_Spaces (N : Natural) is
   begin
      for I in 1 .. N loop
         Put (" ");
      end loop;
   end Put_Spaces;

   --  S, then spaces up to Width
   procedure Put_Padded (S : String; Width : Natural) is
   begin
      Put (S);
      if S'Length < Width then
         Put_Spaces (Width - S'Length);
      end if;
   end Put_Padded;

   procedure Put_Priority (C : Data_Class) is
   begin
      Put (" ");
      Put_Padded ((case C is
                      when High   => "HIGH",
                      when Medium => "MEDIUM",
                      when Low    => "LOW"),
                   Priority_Width);
      Put ("  ");
   end Put_Priority;

   ---------------------------------------------------------------------------
   --  A short description of a message, built in a buffer so it can be
   --  padded to the Message column, e.g.
   --    Your text: "Hello class"
   --    Raw data: 256 bytes (00..FF)
   --    Numbers: 100 digits 0123456789...
   ---------------------------------------------------------------------------
   type Line_Buffer is record
      S   : String (1 .. 48) := [others => ' '];
      Len : Natural := 0;
   end record;

   procedure Add (B : in out Line_Buffer; S : String) is
   begin
      for C of S loop
         if B.Len < B.S'Last then
            B.Len := B.Len + 1;
            B.S (B.Len) := C;
         end if;
      end loop;
   end Add;

   procedure Add_Byte_As_Char (B : in out Line_Buffer; V : Unsigned_8) is
   begin
      Add (B, [1 => (if V in 32 .. 126 then Character'Val (V) else '.')]);
   end Add_Byte_As_Char;

   procedure Add_Dec (B : in out Line_Buffer; V : Natural) is
   begin
      if V >= 10 then
         Add_Dec (B, V / 10);
      end if;
      Add (B, [1 => Character'Val (Character'Pos ('0') + V mod 10)]);
   end Add_Dec;

   procedure Add_Hex (B : in out Line_Buffer; V : Unsigned_8) is
      Hex : constant String := "0123456789ABCDEF";
   begin
      Add (B, [Hex (Hex'First + Natural (V / 16)), Hex (Hex'First + Natural (V mod 16))]);
   end Add_Hex;

   procedure Put_Description (M : Message) is
      B : Line_Buffer;
   begin
      case M.Kind is
         when Text =>
            Add (B, "Your text: """);
            for I in 1 .. Natural'Min (M.Length, Text_Shown) loop
               Add_Byte_As_Char (B, M.Data (I));
            end loop;
            if M.Length > Text_Shown then
               Add (B, "...");
            end if;
            Add (B, """");

         when Binary =>
            Add (B, "Raw data: ");
            Add_Dec (B, M.Length);
            Add (B, " bytes");
            if M.Length > 0 then
               Add (B, " (");
               Add_Hex (B, M.Data (1));
               Add (B, "..");
               Add_Hex (B, M.Data (M.Length));
               Add (B, ")");
            end if;

         when Numbers =>
            Add (B, "Numbers: ");
            Add_Dec (B, M.Length);
            Add (B, " digits ");
            for I in 1 .. Natural'Min (M.Length, 10) loop
               Add_Byte_As_Char (B, M.Data (I));
            end loop;
            if M.Length > 10 then
               Add (B, "...");
            end if;
      end case;
      Put_Padded (B.S (1 .. B.Len), Message_Width);
      Put ("  ");
   end Put_Description;

   --  CPU clock ticks as milliseconds: "0.85 ms"
   procedure Put_Ms (Ticks : Unsigned_64) is
      Per_Ms     : constant Unsigned_64 := Unsigned_64 (NEORV32.MTime.Ticks_Per_Millisecond);
      Hundredths : constant Unsigned_64 := (Ticks mod Per_Ms) * 100 / Per_Ms;
   begin
      Put_Dec (Ticks / Per_Ms);
      Put (".");
      if Hundredths < 10 then
         Put ("0");
      end if;
      Put_Dec (Hundredths);
      Put (" ms");
   end Put_Ms;

   ---------------------------------------------------------------------------
   --  Sending and receiving whole messages
   ---------------------------------------------------------------------------
   procedure Send_Message (Class : Data_Class; M : Message; Sent_All : out Boolean)
   is
      Result : Send_Result;
   begin
      Sent_All := True;
      for F in 0 .. Fragments (M.Length) - 1 loop
         Send_Retry (Class, Make_Fragment (M, F), Result);
         if Result /= OK then
            Sent_All := False;
            return;
         end if;
      end loop;
   end Send_Message;

   --  Send M back on the class it came from, marked as an echo.
   procedure Answer (Class : Data_Class; M : Message; Sent_All : out Boolean) is
      Back : Message := M;
   begin
      Back.Echo := True;
      Send_Message (Class, Back, Sent_All);
   end Answer;

   --  Take at most one frame and feed it to its class's reassembly.
   --  Got_Message is True when that frame completed a message.
   procedure Receive_One
     (Got_Message : out Boolean; Class : out Data_Class; M : out Message)
   is
      Frame  : RX_Frame;
      Got    : Receive_Result;
      Result : Assembly_Result;
   begin
      Got_Message := False;
      Class       := Low;
      M           := (others => <>);

      Driver.Receive_Next (Frame, Got);
      if Got /= OK then
         return;
      end if;

      Class := Frame.Class;
      Add_Fragment (Assemblies (Class), Frame, Result, M);
      Got_Message := Result = Complete;
      --  Dropped (a lost piece) shows up as a message that never comes
      --  back; frames that are not messages are ignored.
   end Receive_One;

   ---------------------------------------------------------------------------
   --  The three messages
   ---------------------------------------------------------------------------
   function Text_Message (Line : String) return Message is
      M : Message := (Kind => Text, Length => Line'Length, others => <>);
   begin
      for I in 1 .. Line'Length loop
         M.Data (I) := Character'Pos (Line (Line'First + I - 1));
      end loop;
      return M;
   end Text_Message;

   function Binary_Message return Message is
      M : Message := (Kind => Binary, Length => Max_Length, others => <>);
   begin
      for I in 1 .. Max_Length loop
         M.Data (I) := Unsigned_8 (I - 1);        --  00, 01, .. FF
      end loop;
      return M;
   end Binary_Message;

   function Numbers_Message return Message is
      M : Message := (Kind => Numbers, Length => Numbers_Length, others => <>);
   begin
      for I in 1 .. Numbers_Length loop
         M.Data (I) := Character'Pos ('0') + Unsigned_8 ((I - 1) mod 10);
      end loop;
      return M;
   end Numbers_Message;

   ---------------------------------------------------------------------------
   --  Sender (board A)
   ---------------------------------------------------------------------------
   type Outcome is (Matched, Mismatch, Timed_Out, Send_Failed);

   procedure Put_Outcome (O : Outcome) is
   begin
      Put_Padded ((case O is
                      when Matched     => "OK",
                      when Mismatch    => "WRONG",
                      when Timed_Out   => "NO REPLY",
                      when Send_Failed => "NOT SENT"),
                   Result_Width);
      Put ("  ");
   end Put_Outcome;

   --  Print where an echo first differs from what was sent.
   procedure Put_Difference (Sent, Back : Message) is
   begin
      if Back.Length /= Sent.Length then
         Put ("      came back with ");
         Put_Dec (Unsigned_32 (Back.Length));
         Put (" bytes instead of ");
         Put_Dec (Unsigned_32 (Sent.Length));
         Put_Line ("");
         return;
      end if;
      for I in 1 .. Sent.Length loop
         if Back.Data (I) /= Sent.Data (I) then
            Put ("      first difference at byte ");
            Put_Dec (Unsigned_32 (I - 1));
            Put (": sent ");
            Put_Hex (Sent.Data (I));
            Put (", got ");
            Put_Hex (Back.Data (I));
            Put_Line ("");
            return;
         end if;
      end loop;
   end Put_Difference;

   --  One table row: send M on Class, wait for it to come back, and print
   --  the result and the time there and back.
   procedure Exchange (Class : Data_Class; M : Message; Result : out Outcome)
   is
      Start       : Unsigned_64;
      Sent_All    : Boolean;
      Answered    : Boolean;
      Got_Message : Boolean;
      From        : Data_Class;
      Back        : Message;
   begin
      Put_Priority (Class);
      Put_Description (M);

      Start := Now;                --  after printing: time the link, not the UART
      Send_Message (Class, M, Sent_All);
      if not Sent_All then
         Result := Send_Failed;
         Put_Outcome (Result);
         Put_Line ("");
         return;
      end if;

      loop
         Driver.Poll;
         Receive_One (Got_Message, From, Back);
         if Got_Message then
            if not Back.Echo then
               --  A message to send back: our own in loopback, or the partner's.
               Answer (From, Back, Answered);
            elsif From = Class and then Back.Id = M.Id then
               declare
                  Took : constant Unsigned_64 := Now - Start;
               begin
                  Result := (if Same_Content (Back, M) then Matched else Mismatch);
                  Put_Outcome (Result);
                  Put_Ms (Took);
                  Put_Line ("");
                  if Result = Mismatch then
                     Put_Difference (M, Back);
                  end if;
               end;
               return;
            end if;
            --  Otherwise a late echo of an earlier message: ignore it.
         end if;
         exit when Elapsed_Ms (Start) >= Reply_Timeout_Ms;
      end loop;

      Result := Timed_Out;
      Put_Outcome (Result);
      Put_Line ("");
   end Exchange;

   procedure Put_Table_Heading (Message_Title, Last_Title : String) is
   begin
      Put (" ");
      Put_Padded ("Priority", Priority_Width);
      Put ("  ");
      Put_Padded (Message_Title, Message_Width);
      Put ("  ");
      Put_Line (Last_Title);
      Put (" ");
      Put_Padded ("--------", Priority_Width);
      Put ("  ");
      Put_Padded ("----------------------------------", Message_Width);
      Put ("  ");
      Put_Line ("--------------------------");
   end Put_Table_Heading;

   procedure Run_Sender (Loopback : Boolean) is
      Default_Text : constant String := "Hello from QOLink board A";
      Line         : String (1 .. Text_Max_Length);
      Last         : Natural;
      Messages     : array (Message_Kind) of Message;
      Results      : array (Data_Class, Message_Kind) of Outcome;
      Next_Id      : Unsigned_8 := 0;
      Recovered    : Boolean;
      M            : Message;
      Good         : Natural;
      Stats        : Driver_Stats;
   begin
      Driver.Initialize (Loopback => Loopback);
      Put_Line ("Connecting to the other board...");
      Bring_Up;

      loop
         if NEORV32.Simulation_Build then
            Line (1 .. Default_Text'Length) := Default_Text;
            Last := Default_Text'Length;
         else
            Put_Line ("");
            Put_Line ("Type a message and press Enter:");
            Put ("> ");
            NEORV32.UART0.Get_Line (Line, Last);
         end if;

         Messages :=
           [Text    => Text_Message (Line (1 .. Last)),
            Binary  => Binary_Message,
            Numbers => Numbers_Message];

         Put_Line ("");
         Put_Line ("Each message goes to the other board and comes back.");
         Put_Line ("Latency = time for the whole message to get there and back.");
         Put_Line ("");
         Put_Table_Heading ("Message", "Result    Latency");

         for C in reverse Data_Class loop                --  High, Medium, Low
            for K in Message_Kind loop
               Driver.Poll;
               Recover_If_Needed (Recovered);
               Next_Id := Next_Id + 1;
               M := Messages (K);
               M.Id := Next_Id;
               Exchange (C, M, Results (C, K));
            end loop;
            if C /= Low then
               Put_Line ("");
            end if;
         end loop;

         Good := 0;
         for C in Data_Class loop
            for K in Message_Kind loop
               if Results (C, K) = Matched then
                  Good := Good + 1;
               end if;
            end loop;
         end loop;
         Failures := 9 - Good;

         Driver.Get_Stats (Stats);
         Put_Line ("");
         Put (" ");
         Put_Dec (Unsigned_32 (Good));
         Put_Line (" of 9 messages came back exactly as they were sent.");
         Put (" Errors caught on the cable since start-up: ");
         Put_Dec (Unsigned_32 (Stats.CRC_Errors) + Unsigned_32 (Stats.Aborted_Frames));
         Put_Line ("");
         Put (" ");
         Verdict;

         exit when NEORV32.Simulation_Build;
      end loop;
   end Run_Sender;

   ---------------------------------------------------------------------------
   --  Echo (board B)
   ---------------------------------------------------------------------------
   procedure Run_Echo is
      Got_Message : Boolean;
      From        : Data_Class;
      M           : Message;
      Recovered   : Boolean;
      Sent_Back   : Boolean;
   begin
      Driver.Initialize (Loopback => False);
      Put_Line ("Connecting to the other board...");
      Bring_Up;
      Put_Line ("");
      Put_Line ("Waiting for messages. Each one is sent straight back.");
      Put_Line ("");
      Put_Table_Heading ("Message received", "Sent back");

      loop
         Driver.Poll;
         Recover_If_Needed (Recovered);
         Receive_One (Got_Message, From, M);

         if Got_Message and then not M.Echo then
            Answer (From, M, Sent_Back);     --  first, so printing adds no delay
            Put_Priority (From);
            Put_Description (M);
            Put_Line (if Sent_Back then "yes" else "no (link busy or down)");
         end if;
      end loop;
   end Run_Echo;

end Message_Demo;
