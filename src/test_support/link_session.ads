--  Link_Session: keeping a link up for the long-running demo apps.

with Interfaces;      use Interfaces;
with QOLink.Protocol; use QOLink.Protocol;
with QOLink.Types;    use QOLink.Types;

package Link_Session is

   --  Link resets done by Recover_If_Needed so far.
   Resets : Unsigned_32 := 0;

   --  Wait, for as long as it takes, until the link is Up. Resets a
   --  faulted link. Prints the state once a second while waiting, so the
   --  operator can see the board is waiting for its partner.
   procedure Bring_Up;

   --  If the link is no longer Up, reset it and bring it up again.
   procedure Recover_If_Needed (Recovered : out Boolean);

   --  Send, retrying while the TX FIFO is full, for up to the class timeout
   --  (Test_Console.Class_Timeout_Ms).
   procedure Send_Retry
     (Class : Data_Class; Data : Payload; Result : out Send_Result);

end Link_Session;
