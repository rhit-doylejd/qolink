package body QOLink.Types
  with SPARK_Mode
is

   --------------
   -- To_Words --
   --------------

   function To_Words (P : Payload) return Payload_Words is
      Result : Payload_Words := [others => 0];
   begin
      for W in Word_Index loop
         Result (W) :=
           Pack (P (Byte_Index (4 * Natural (W))),
                 P (Byte_Index (4 * Natural (W) + 1)),
                 P (Byte_Index (4 * Natural (W) + 2)),
                 P (Byte_Index (4 * Natural (W) + 3)));

         pragma Loop_Invariant
           (for all I in Byte_Index =>
              (if Word_Of (I) <= W
               then Lane (Result (Word_Of (I)), Lane_Of (I)) = P (I)));
      end loop;
      return Result;
   end To_Words;

   ----------------
   -- To_Payload --
   ----------------

   function To_Payload (W : Payload_Words) return Payload is
      Result : Payload := Zero_Payload;
   begin
      for I in Byte_Index loop
         Result (I) := Lane (W (Word_Of (I)), Lane_Of (I));

         pragma Loop_Invariant
           (for all J in Byte_Index'First .. I =>
              Result (J) = Lane (W (Word_Of (J)), Lane_Of (J)));
      end loop;
      return Result;
   end To_Payload;

   ----------------------
   -- Lemma_Round_Trip --
   ----------------------

   procedure Lemma_Round_Trip (P : Payload) is null;

end QOLink.Types;
