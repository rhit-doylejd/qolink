--  Link_Tests: driver bring-up tests for one board that is its own partner
--  (ADR-0009).
--
--    Internal_Loopback = True    LINK_CTRL[0] = 1, no wiring needed.
--    Internal_Loopback = False   TX pin jumpered to RX pin on the board.
--
--  Test 5 (fault and recovery) removes the signal: in internal loopback
--  by clearing LINK_CTRL[0]; externally by asking the operator to pull the
--  jumper. Without an operator it times out and is reported as SKIPPED.

package Link_Tests is

   procedure Run (Internal_Loopback : Boolean);

end Link_Tests;
