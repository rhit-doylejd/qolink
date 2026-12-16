package body QOLink.Messages
  with SPARK_Mode
is

   Echo_Flag : constant Unsigned_8 := 16#80#;

   function Kind_Code (K : Message_Kind) return Unsigned_8 is
     (case K is
         when Text   => 1,
         when Binary => 2,
         when Numbers => 3);

   -------------------
   -- Make_Fragment --
   -------------------

   function Make_Fragment
     (M : Message; Index : Fragment_Index) return Payload
   is
      Used   : constant Fragment_Bytes := Bytes_In (M.Length, Index);
      Offset : constant Natural := Index * Data_Per_Fragment;
      P      : Payload := Zero_Payload;
   begin
      P (0) := Magic;
      P (1) := Kind_Code (M.Kind) or (if M.Echo then Echo_Flag else 0);
      P (2) := M.Id;
      P (3) := Unsigned_8 (Index);
      P (4) := Unsigned_8 (Fragments (M.Length));
      P (5) := Unsigned_8 (Used);

      for K in 0 .. Used - 1 loop
         P (Byte_Index (Header_Bytes + K)) := M.Data (Offset + K + 1);

         pragma Loop_Invariant
           (P (0) = Magic
            and then P (2) = M.Id
            and then P (3) = Unsigned_8 (Index)
            and then P (4) = Unsigned_8 (Fragments (M.Length))
            and then P (5) = Unsigned_8 (Used)
            and then
              (for all J in 0 .. K =>
                 P (Byte_Index (Header_Bytes + J)) = M.Data (Offset + J + 1)));
      end loop;
      return P;
   end Make_Fragment;

   ------------------
   -- Add_Fragment --
   ------------------

   procedure Add_Fragment
     (A      : in out Assembly;
      Frame  : RX_Frame;
      Result : out Assembly_Result;
      Whole  : out Message)
   is
      P         : Payload renames Frame.Data;
      Kind_Byte : constant Unsigned_8 := P (1) and not Echo_Flag;
      Index     : constant Natural := Unsigned_8'Pos (P (3));
      Count     : constant Natural := Unsigned_8'Pos (P (4));
      Used      : constant Natural := Unsigned_8'Pos (P (5));
      Kind      : Message_Kind;
   begin
      Whole := (others => <>);

      --  Header checks: anything else is not one of our fragments.
      if P (0) /= Magic
        or else Kind_Byte not in 1 .. 3
        or else Count not in Fragment_Count
        or else Index >= Count
        or else Used > Data_Per_Fragment
        or else (Index < Count - 1 and then Used /= Data_Per_Fragment)
      then
         Result := Not_A_Message;
         return;
      end if;

      Kind := (case Kind_Byte is
                  when 1      => Text,
                  when 2      => Binary,
                  when others => Numbers);

      if Index = 0 then
         --  First fragment: start a new message (drops any partial one).
         A := (Active => True,
               Kind   => Kind,
               Id     => P (2),
               Echo   => (P (1) and Echo_Flag) /= 0,
               Count  => Count,
               Next   => 0,
               Length => 0,
               Data   => [others => 0]);

      elsif not A.Active
        or else Frame.Missed /= 0
        or else Index /= A.Next
        or else Count /= A.Count
        or else P (2) /= A.Id
        or else Kind /= A.Kind
      then
         A.Active := False;
         Result := Dropped;
         return;
      end if;

      if A.Length + Used > Max_Length or else A.Next >= A.Count then
         A.Active := False;
         Result := Dropped;
         return;
      end if;

      for K in 0 .. Used - 1 loop
         A.Data (A.Length + K + 1) := P (Byte_Index (Header_Bytes + K));
      end loop;
      A.Length := A.Length + Used;
      A.Next   := A.Next + 1;

      if A.Next < A.Count then
         Result := In_Progress;
         return;
      end if;

      --  Last fragment: the message is complete. Its length must give the
      --  same fragment count the sender used.
      A.Active := False;
      if Fragments (A.Length) /= A.Count then
         Result := Dropped;
         return;
      end if;

      Whole := (Kind   => A.Kind,
                Id     => A.Id,
                Echo   => A.Echo,
                Length => A.Length,
                Data   => A.Data);
      Result := Complete;
   end Add_Fragment;

end QOLink.Messages;
