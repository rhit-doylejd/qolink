with QOLink.Driver;
with Test_Console; use Test_Console;

package body Link_Session is

   package Driver renames QOLink.Driver;

   procedure Bring_Up is
      Link_Up : Boolean;
   begin
      loop
         Driver.Wait_Until_Up (Timeout_Ms => 1_000, Link_Up => Link_Up);
         exit when Link_Up;
         Put ("  still waiting for the other board (link state ");
         Put (Driver.State);
         Put_Line (") - check the wires and that both boards are on");
         if Driver.State = Fault then
            Driver.Reset_Link;
         end if;
      end loop;
      Put_Line ("  connected.");
   end Bring_Up;

   procedure Recover_If_Needed (Recovered : out Boolean) is
   begin
      Recovered := Driver.State /= Up;
      if Recovered then
         Put ("  link lost (state ");
         Put (Driver.State);
         Put_Line ("), resetting");
         Resets := Resets + 1;
         Driver.Reset_Link;
         Bring_Up;
      end if;
   end Recover_If_Needed;

   procedure Send_Retry
     (Class : Data_Class; Data : Payload; Result : out Send_Result)
   is
      Start : constant Unsigned_64 := Now;
   begin
      loop
         Driver.Send (Class, Data, Result);
         exit when Result /= No_Room
           or else Elapsed_Ms (Start) >= Unsigned_64 (Class_Timeout_Ms (Class));
         Driver.Poll;
      end loop;
   end Send_Retry;

end Link_Session;
