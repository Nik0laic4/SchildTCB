-- =============================================================================
-- Schild TCB — Root-task CSpace slot map (GENERATED — DO NOT EDIT).
--
-- Source of truth: tools/sel4/src/slot_map.toml.
-- Regenerate with: python3 scripts/gen_slot_map.py
--
-- The root CNode is 2^19 slots (524288).  Every dynamically-created object is
-- placed at a slot >= Slot_Base so it can never collide with the boot-time
-- untyped-cap region.  This package holds ONLY the data (Slot_Base + offsets);
-- the mechanism (retype/map/mint) stays in Schild_Sel4_Syscall.
-- =============================================================================

with Interfaces; use Interfaces;

package Schild_Slot_Map
  with SPARK_Mode => On
is
   subtype Cap_Ref is Unsigned_64;

   Slot_Base : constant Cap_Ref := 4096;

   MLS_EP_Slot                    : constant Cap_Ref := Slot_Base + 0;   -- 4096
   MLS_Fault_Slot                 : constant Cap_Ref := Slot_Base + 1;   -- 4097
   MLS_TCB_Slot                   : constant Cap_Ref := Slot_Base + 2;   -- 4098
   MLS_IPC_Frame_Slot             : constant Cap_Ref := Slot_Base + 3;   -- 4099
   MLS_SC_Slot                    : constant Cap_Ref := Slot_Base + 4;   -- 4100
   MLS_Reply_Slot                 : constant Cap_Ref := Slot_Base + 5;   -- 4101
   Net_EP_Slot                    : constant Cap_Ref := Slot_Base + 6;   -- 4102
   Net_TCB_Slot                   : constant Cap_Ref := Slot_Base + 7;   -- 4103
   Net_IPC_Slot                   : constant Cap_Ref := Slot_Base + 8;   -- 4104
   Net_CSpace_Slot                : constant Cap_Ref := Slot_Base + 9;   -- 4105
   Net_PML4_Slot                  : constant Cap_Ref := Slot_Base + 10;   -- 4106
   Net_PDPT_Slot                  : constant Cap_Ref := Slot_Base + 11;   -- 4107
   Net_PD_Slot                    : constant Cap_Ref := Slot_Base + 12;   -- 4108
   Net_PT_Lo_Slot                 : constant Cap_Ref := Slot_Base + 13;   -- 4109
   Net_PT_Mmio_Slot               : constant Cap_Ref := Slot_Base + 14;   -- 4110
   Net_SC_Slot                    : constant Cap_Ref := Slot_Base + 15;   -- 4111
   Net_Reply_Slot                 : constant Cap_Ref := Slot_Base + 16;   -- 4112
   Net_Fault_Root_Slot            : constant Cap_Ref := Slot_Base + 17;   -- 4113
   Root_Fault_EP_Slot             : constant Cap_Ref := Slot_Base + 18;   -- 4114
   Timeout_EP_Slot                : constant Cap_Ref := Slot_Base + 19;   -- 4115
   IRQ_Ntfn_Slot                  : constant Cap_Ref := Slot_Base + 20;   -- 4116
   IRQ_Handler_Slot               : constant Cap_Ref := Slot_Base + 21;   -- 4117
   IRQ_Ntfn_Badged_Slot           : constant Cap_Ref := Slot_Base + 22;   -- 4118
   Service_EP_Slot                : constant Cap_Ref := Slot_Base + 2048;   -- 6144
   Reply_Obj_Slot                 : constant Cap_Ref := Slot_Base + 2049;   -- 6145
   IRQ_SC_Slot                    : constant Cap_Ref := Slot_Base + 2050;   -- 6146
   PIT_IOPort_Slot                : constant Cap_Ref := Slot_Base + 2051;   -- 6147
   Flooder_EP_Slot                : constant Cap_Ref := Slot_Base + 2052;   -- 6148
   Flooder_TCB_Slot               : constant Cap_Ref := Slot_Base + 2053;   -- 6149
   Flooder_IPC_Frame_Slot         : constant Cap_Ref := Slot_Base + 2054;   -- 6150
   Flooder_Reply_Slot             : constant Cap_Ref := Slot_Base + 2055;   -- 6151
   Flooder_CSpace_Slot            : constant Cap_Ref := Slot_Base + 2056;   -- 6152
   Flooder_Stack_Frame_Slot       : constant Cap_Ref := Slot_Base + 2057;   -- 6153
   Flooder_SC_Slot                : constant Cap_Ref := Slot_Base + 2058;   -- 6154
   Timer_IRQ_Handler_Slot         : constant Cap_Ref := Slot_Base + 2059;   -- 6155
   Ntfn_Timer_Badged_Slot         : constant Cap_Ref := Slot_Base + 2060;   -- 6156
   Drop_Reply_Obj_Slot            : constant Cap_Ref := Slot_Base + 2061;   -- 6157
   Config_EP_Slot                 : constant Cap_Ref := Slot_Base + 23;   -- 4119
   Config_Fault_Slot              : constant Cap_Ref := Slot_Base + 24;   -- 4120
   Config_TCB_Slot                : constant Cap_Ref := Slot_Base + 25;   -- 4121
   Config_IPC_Frame_Slot          : constant Cap_Ref := Slot_Base + 26;   -- 4122
   Config_SC_Slot                 : constant Cap_Ref := Slot_Base + 27;   -- 4123
   Config_Reply_Slot              : constant Cap_Ref := Slot_Base + 28;   -- 4124
   MLS_CSpace_Slot                : constant Cap_Ref := Slot_Base + 32;   -- 4128
   Config_CSpace_Slot             : constant Cap_Ref := Slot_Base + 33;   -- 4129
   Shared_Frame_Slot              : constant Cap_Ref := Slot_Base + 29;   -- 4125
   Shared_Frame_Copy_Slot         : constant Cap_Ref := Slot_Base + 30;   -- 4126
   Ecam_Frame_Slot                : constant Cap_Ref := Slot_Base + 31;   -- 4127
   Nvme_Frame_Slot                : constant Cap_Ref := Slot_Base + 93;   -- 4189
   Ecam_Frames_Base               : constant Cap_Ref := Slot_Base + 8192;   -- 12288
   MLS_Rings_Data_Base            : constant Cap_Ref := Slot_Base + 34;   -- 4130
   MLS_Rings_Head_Base            : constant Cap_Ref := Slot_Base + 39;   -- 4135
   MLS_Rings_Data_Mint_Base       : constant Cap_Ref := Slot_Base + 44;   -- 4140
   MLS_Rings_Head_Mint_Base       : constant Cap_Ref := Slot_Base + 49;   -- 4145
   Image_Frame_Base               : constant Cap_Ref := Slot_Base + 128;   -- 4224
   MMIO_Frame_Base                : constant Cap_Ref := Slot_Base + 512;   -- 4608
   FS_EP_Slot                     : constant Cap_Ref := Slot_Base + 64;   -- 4160
   FS_TCB_Slot                    : constant Cap_Ref := Slot_Base + 65;   -- 4161
   FS_IPC_Slot                    : constant Cap_Ref := Slot_Base + 66;   -- 4162
   FS_CSpace_Slot                 : constant Cap_Ref := Slot_Base + 67;   -- 4163
   FS_SC_Slot                     : constant Cap_Ref := Slot_Base + 68;   -- 4164
   FS_Reply_Slot                  : constant Cap_Ref := Slot_Base + 69;   -- 4165
   FS_Fault_Root_Slot             : constant Cap_Ref := Slot_Base + 70;   -- 4166
   FS_PML4_Slot                   : constant Cap_Ref := Slot_Base + 71;   -- 4167
   FS_PDPT_Slot                   : constant Cap_Ref := Slot_Base + 72;   -- 4168
   FS_PD_Slot                     : constant Cap_Ref := Slot_Base + 73;   -- 4169
   FS_PT_Lo_Slot                  : constant Cap_Ref := Slot_Base + 74;   -- 4170
   FS_PT_Mmio_Slot                : constant Cap_Ref := Slot_Base + 75;   -- 4171
   FS_Shared_Frame_Copy_Slot      : constant Cap_Ref := Slot_Base + 76;   -- 4172
   FS_Image_Frame_Base            : constant Cap_Ref := Slot_Base + 384;   -- 4480
   FS_Nvme_Frame_Base             : constant Cap_Ref := Slot_Base + 1024;   -- fallback
   Root_MLS_EP_Badged_Slot        : constant Cap_Ref := Slot_Base + 80;   -- 4176
   Root_Net_EP_Badged_Slot        : constant Cap_Ref := Slot_Base + 81;   -- 4177
   Root_Config_EP_Badged_Slot     : constant Cap_Ref := Slot_Base + 82;   -- 4178
   Root_FS_EP_Badged_Slot         : constant Cap_Ref := Slot_Base + 83;   -- 4179
   Net_Ping_Ntfn_Slot             : constant Cap_Ref := Slot_Base + 77;   -- 4173
   MLS_Ping_Ntfn_Slot             : constant Cap_Ref := Slot_Base + 78;   -- 4174
   Config_Ping_Ntfn_Slot          : constant Cap_Ref := Slot_Base + 79;   -- 4175
   FS_Ping_Ntfn_Slot              : constant Cap_Ref := Slot_Base + 89;   -- 4185
   MLS_Ping_Ntfn_Badged_Slot      : constant Cap_Ref := Slot_Base + 90;   -- 4186
   Config_Ping_Ntfn_Badged_Slot   : constant Cap_Ref := Slot_Base + 91;   -- 4187
   Hpet_Frame_Slot                : constant Cap_Ref := Slot_Base + 92;   -- 4188
   Lapic_Frame_Slot               : constant Cap_Ref := Slot_Base + 2062;   -- 6158
   PCI_IOPort_Slot                : constant Cap_Ref := Slot_Base + 2063;   -- 6159
   MLS_Shared_Frame_Slot          : constant Cap_Ref := Slot_Base + 84;   -- 4180
   MLS_Shared_Frame_Copy_Slot     : constant Cap_Ref := Slot_Base + 54;   -- 4150
   MLS_PML4_Slot                  : constant Cap_Ref := Slot_Base + 85;   -- 4181
   MLS_PDPT_Slot                  : constant Cap_Ref := Slot_Base + 86;   -- 4182
   MLS_PD_Slot                    : constant Cap_Ref := Slot_Base + 87;   -- 4183
   MLS_PT_Lo_Slot                 : constant Cap_Ref := Slot_Base + 88;   -- 4184
   MLS_Image_Frame_Base           : constant Cap_Ref := Slot_Base + 55;   -- 4151
   Config_Shared_Frame_Slot       : constant Cap_Ref := Slot_Base + 310;   -- 4406
   Config_Shared_Frame_Copy_Slot  : constant Cap_Ref := Slot_Base + 311;   -- 4407
   Config_PML4_Slot               : constant Cap_Ref := Slot_Base + 312;   -- 4408
   Config_PDPT_Slot               : constant Cap_Ref := Slot_Base + 313;   -- 4409
   Config_PD_Slot                 : constant Cap_Ref := Slot_Base + 314;   -- 4410
   Config_PT_Lo_Slot              : constant Cap_Ref := Slot_Base + 315;   -- 4411
   Config_Image_Frame_Base        : constant Cap_Ref := Slot_Base + 300;   -- 4396
   Net_Image_Frame_Base           : constant Cap_Ref := Slot_Base + 316;   -- 4412
   Net_Shared_Frame_Slot          : constant Cap_Ref := Slot_Base + 356;   -- 4452
   Net_Shared_Frame_Copy_Slot     : constant Cap_Ref := Slot_Base + 357;   -- 4453
   Net_DMA_Frame_Base             : constant Cap_Ref := Slot_Base + 1500;   -- 5596..5604
   Bootstrap_PML4_Slot            : constant Cap_Ref := Slot_Base + 3556;   -- 7652
   Bootstrap_PDPT_Slot            : constant Cap_Ref := Slot_Base + 3557;   -- 7653
   Bootstrap_PD_Slot              : constant Cap_Ref := Slot_Base + 3558;   -- 7654
   Bootstrap_PT_Lo_Slot           : constant Cap_Ref := Slot_Base + 3559;   -- 7655
   Bootstrap_TCB_Slot             : constant Cap_Ref := Slot_Base + 3560;   -- 7656
   Bootstrap_SC_Slot              : constant Cap_Ref := Slot_Base + 3561;   -- 7657
   Bootstrap_Reply_Slot           : constant Cap_Ref := Slot_Base + 3562;   -- 7658
   Bootstrap_IPC_Frame_Slot       : constant Cap_Ref := Slot_Base + 3563;   -- 7659
   Bootstrap_PT_Hi_Slot           : constant Cap_Ref := Slot_Base + 3564;   -- 7660
   Bootstrap_PT_Hi2_Slot          : constant Cap_Ref := Slot_Base + 3565;   -- 7661
   Bootstrap_BootInfo_Copy_Slot   : constant Cap_Ref := Slot_Base + 3566;   -- 7662
   Bootstrap_Fault_EP_Slot        : constant Cap_Ref := Slot_Base + 3567;   -- 7663
   Bootstrap_BootInfo_Frame_Slot  : constant Cap_Ref := Slot_Base + 3568;   -- 7664
   Bootstrap_BootInfo_Frame2_Slot : constant Cap_Ref := Slot_Base + 3569;   -- 7665
   Bootstrap_BootInfo_Copy2_Slot  : constant Cap_Ref := Slot_Base + 3570;   -- 7666
   Bootstrap_Image_Frame_Base     : constant Cap_Ref := Slot_Base + 3571;   -- 7667
   Bootstrap_Unbind_Ntfn_Slot     : constant Cap_Ref := Slot_Base + 5400;   -- 9496 (free: above ELF frames 7667..7904 + mints 8867..9104, below ECAM 12288)

end Schild_Slot_Map;
