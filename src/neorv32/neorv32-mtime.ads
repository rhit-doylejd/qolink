--  NEORV32.MTime: the 64-bit machine timer in the CLINT.
--
--  MTIME counts processor clock cycles (Clock_Hz per second) from reset.
--  Needs IO_CLINT_EN => true in hw/rtl/qolink_cpu.vhd; without the CLINT,
--  reading it is a bus error.

with Interfaces;

package NEORV32.MTime
  with SPARK_Mode,
       Abstract_State => (Timer with External => Async_Writers),
       Initializes    => Timer   --  the hardware counter always runs
is

   Ticks_Per_Millisecond : constant := Clock_Hz / 1_000;
   Ticks_Per_Microsecond : constant := Clock_Hz / 1_000_000;

   --  Current MTIME value. Safe across the low-word carry.
   function Clock return Interfaces.Unsigned_64
   with
     Volatile_Function,
     Global => Timer;

end NEORV32.MTime;
