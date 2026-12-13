package body Round_Trip_Format
  with SPARK_Mode
is

   --  Field positions (see the table in the spec)
   Magic_At      : constant Byte_Index := 0;
   Class_At      : constant Byte_Index := 1;
   Round_At      : constant Byte_Index := 2;
   Sent_At_At    : constant Byte_Index := 6;
   Latency_At    : constant Byte_Index := 14;
   Count_At      : constant Byte_Index := 18;
   Filler_First  : constant Byte_Index := 22;

   subtype U32_Start is Byte_Index range 0 .. Byte_Index'Last - 3;
   subtype U64_Start is Byte_Index range 0 .. Byte_Index'Last - 7;

   procedure Set_U32 (P : in out Payload; At_Byte : U32_Start; V : Unsigned_32)
   is
   begin
      for K in Byte_Index range 0 .. 3 loop
         P (At_Byte + K) :=
           Unsigned_8 (Shift_Right (V, 8 * Natural (K)) and 16#FF#);
      end loop;
   end Set_U32;

   function Get_U32 (P : Payload; At_Byte : U32_Start) return Unsigned_32 is
      V : Unsigned_32 := 0;
   begin
      for K in reverse Byte_Index range 0 .. 3 loop
         V := Shift_Left (V, 8) or Unsigned_32 (P (At_Byte + K));
      end loop;
      return V;
   end Get_U32;

   procedure Set_U64 (P : in out Payload; At_Byte : U64_Start; V : Unsigned_64)
   is
   begin
      for K in Byte_Index range 0 .. 7 loop
         P (At_Byte + K) :=
           Unsigned_8 (Shift_Right (V, 8 * Natural (K)) and 16#FF#);
      end loop;
   end Set_U64;

   function Get_U64 (P : Payload; At_Byte : U64_Start) return Unsigned_64 is
      V : Unsigned_64 := 0;
   begin
      for K in reverse Byte_Index range 0 .. 7 loop
         V := Shift_Left (V, 8) or Unsigned_64 (P (At_Byte + K));
      end loop;
      return V;
   end Get_U64;

   function Filler (Round : Unsigned_32; I : Byte_Index) return Unsigned_8 is
     (Unsigned_8 ((Round * 7 + Unsigned_32 (I) * 13) and 16#FF#));

   ---------------
   -- Make_Ping --
   ---------------

   function Make_Ping
     (Class : Data_Class; Round : Unsigned_32; Sent_At : Unsigned_64)
      return Payload
   is
      P : Payload := Zero_Payload;
   begin
      P (Magic_At) := Ping_Magic;
      P (Class_At) := Unsigned_8 (Data_Class'Pos (Class));
      Set_U32 (P, Round_At, Round);
      Set_U64 (P, Sent_At_At, Sent_At);
      for I in Filler_First .. Byte_Index'Last loop
         P (I) := Filler (Round, I);
      end loop;
      return P;
   end Make_Ping;

   ---------------
   -- Make_Echo --
   ---------------

   function Make_Echo
     (Ping : Payload; Latency_In : Unsigned_32; Echo_Count : Unsigned_32)
      return Payload
   is
      P : Payload := Ping;
   begin
      Set_U32 (P, Latency_At, Latency_In);
      Set_U32 (P, Count_At, Echo_Count);
      P (Magic_At) := Echo_Magic;
      return P;
   end Make_Echo;

   ----------------
   -- Is_Echo_Of --
   ----------------

   function Is_Echo_Of
     (Echo : Payload; Class : Data_Class; Round : Unsigned_32)
      return Boolean is
   begin
      if not Is_Echo (Echo)
        or else Echo (Class_At) /= Unsigned_8 (Data_Class'Pos (Class))
        or else Get_U32 (Echo, Round_At) /= Round
      then
         return False;
      end if;

      for I in Filler_First .. Byte_Index'Last loop
         if Echo (I) /= Filler (Round, I) then
            return False;
         end if;
      end loop;
      return True;
   end Is_Echo_Of;

   function Round_Of (P : Payload) return Unsigned_32 is
     (Get_U32 (P, Round_At));

   function Sent_At_Of (P : Payload) return Unsigned_64 is
     (Get_U64 (P, Sent_At_At));

   function Latency_In_Of (P : Payload) return Unsigned_32 is
     (Get_U32 (P, Latency_At));

   function Echo_Count_Of (P : Payload) return Unsigned_32 is
     (Get_U32 (P, Count_At));

end Round_Trip_Format;
