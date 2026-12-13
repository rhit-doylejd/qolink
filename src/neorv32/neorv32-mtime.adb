with System;

package body NEORV32.MTime
  with SPARK_Mode => Off
is

   use Interfaces;

   --  CLINT at 0xFFF4_0000: MSWI[4096] (4 B each), MTIMECMP[4095] (8 B
   --  each), then MTIME. See neorv32_clint.h.
   MTIME_Address : constant := 16#FFF4_BFF8#;

   MTIME_Lo : Unsigned_32
     with Import, Volatile, Address => System'To_Address (MTIME_Address);
   MTIME_Hi : Unsigned_32
     with Import, Volatile, Address => System'To_Address (MTIME_Address + 4);

   -----------
   -- Clock --
   -----------

   --  Same method as neorv32_clint_time_get: read high, low, high again,
   --  and retry if the low word carried into the high word in between.
   function Clock return Unsigned_64 is
      Hi_1, Lo, Hi_2 : Unsigned_32;
   begin
      loop
         Hi_1 := MTIME_Hi;
         Lo   := MTIME_Lo;
         Hi_2 := MTIME_Hi;
         exit when Hi_1 = Hi_2;
      end loop;
      return Shift_Left (Unsigned_64 (Hi_2), 32) or Unsigned_64 (Lo);
   end Clock;

end NEORV32.MTime;
