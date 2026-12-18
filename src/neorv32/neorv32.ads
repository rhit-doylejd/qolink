package NEORV32 is
   Clock_Hz : constant := 100_000_000;

   --  Set by the build, not by hand: 'make hw' / 'make sim'
   --  (-XQOLINK_TARGET=hw|sim -> -gnateDTARGET=..., default hw; see qolink.gpr)
#if TARGET = "sim" then
   Simulation_Build : constant Boolean := True;
#else
   Simulation_Build : constant Boolean := False;
#end if;

end NEORV32;
