-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Net_Frame with SPARK_Mode => On is

   function Find_Http_Body_End (B : Byte_Array; Off, Max : Byte_Index)
     return Natural
   is
      I : Byte_Index := Off;
   begin
      while I + 3 <= Max loop
         pragma Loop_Invariant
           (for all J in Off .. I - 1 => not CRLF_At (B, J));
         pragma Loop_Invariant (I >= Off);
         pragma Loop_Variant (Increases => I);
         if CRLF_At (B, I) then
            return I + 4;
         end if;
         I := I + 1;
      end loop;
      return Not_Found;
   end Find_Http_Body_End;

end Schild_Net_Frame;
