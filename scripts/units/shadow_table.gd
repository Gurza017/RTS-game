extends RefCounted

## СГЕНЕРИРОВАНО tools/shadow_table.py — руками не править.
## Лист → [центр корпуса u, центр тени v, полуось u, полуось v] в долях КАДРА.
## Тень, впечатанная в арт, рисуется эллипсом с этим центром (mm_unit_sprite, shadow_ell).
const TABLE := {
	"res://assets/factions/Goblin/Cannon/Cannon_Down.png": Vector4(0.5000, 0.6289, 0.1719, 0.0977),  # сдвиг -0.0 px
	"res://assets/factions/Goblin/Cannon/Cannon_DownRight.png": Vector4(0.5273, 0.6211, 0.1680, 0.0742),  # сдвиг 2.0 px
	"res://assets/factions/Goblin/Cannon/Cannon_Right.png": Vector4(0.5391, 0.5898, 0.1641, 0.0742),  # сдвиг 2.0 px
	"res://assets/factions/Goblin/Cannon/Cannon_Up.png": Vector4(0.5000, 0.6641, 0.1719, 0.0625),  # сдвиг -0.0 px
	"res://assets/factions/Goblin/Cannon/Cannon_UpRight.png": Vector4(0.5234, 0.5781, 0.1562, 0.0859),  # сдвиг -0.0 px
	"res://assets/factions/Goblin/Goblins building/Goblin Hut.png": Vector4(0.3750, 0.8379, 0.4961, 0.0996),  # сдвиг -32.0 px
	"res://assets/factions/Goblin/Pig Rider_Attack.png": Vector4(0.5039, 0.6230, 0.1035, 0.0254),  # сдвиг -2.5 px
	"res://assets/factions/Goblin/Pig Rider_Idle.png": Vector4(0.5015, 0.6250, 0.0781, 0.0234),  # сдвиг 3.4 px
	"res://assets/factions/Goblin/Pig Rider_Run.png": Vector4(0.5049, 0.6211, 0.0820, 0.0273),  # сдвиг 4.2 px
	"res://assets/factions/Goblin/Spear Goblin_Attack Fast.png": Vector4(0.5234, 0.6406, 0.1035, 0.0273),  # сдвиг 7.5 px
	"res://assets/factions/Goblin/Spear Goblin_Attack Strong.png": Vector4(0.5078, 0.6406, 0.0996, 0.0273),  # сдвиг -0.5 px
	"res://assets/factions/Goblin/Spear Goblin_Idle.png": Vector4(0.5000, 0.6406, 0.0957, 0.0273),  # сдвиг 4.5 px
	"res://assets/factions/Goblin/Spear Goblin_Run.png": Vector4(0.5117, 0.6406, 0.0918, 0.0273),  # сдвиг 7.5 px
	"res://assets/factions/humans/units/Black Units/Archer/Archer_Idle.png": Vector4(0.4863, 0.6719, 0.0911, 0.0365),  # сдвиг -2.1 px
	"res://assets/factions/humans/units/Black Units/Archer/Archer_Run.png": Vector4(0.4844, 0.6719, 0.0938, 0.0365),  # сдвиг -3.0 px
	"res://assets/factions/humans/units/Black Units/Archer/Archer_Shoot.png": Vector4(0.4557, 0.6719, 0.1042, 0.0365),  # сдвиг -5.5 px
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_DownRight_Attack.png": Vector4(0.5406, 0.6266, 0.0703, 0.0328),  # сдвиг 7.5 px
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_DownRight_Defence.png": Vector4(0.5203, 0.6188, 0.0625, 0.0219),  # сдвиг 4.5 px
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Down_Attack.png": Vector4(0.5188, 0.6422, 0.0625, 0.0391),  # сдвиг 3.0 px
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Down_Defence.png": Vector4(0.5156, 0.6234, 0.0625, 0.0203),  # сдвиг 2.0 px
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Idle.png": Vector4(0.4992, 0.6000, 0.0547, 0.0187),  # сдвиг 0.2 px
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Right_Attack.png": Vector4(0.5312, 0.6016, 0.0656, 0.0172),  # сдвиг 5.0 px
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Right_Defence.png": Vector4(0.5148, 0.6016, 0.0594, 0.0172),  # сдвиг 2.8 px
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Run.png": Vector4(0.5031, 0.6000, 0.0578, 0.0187),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_UpRight_Attack.png": Vector4(0.5031, 0.5781, 0.0797, 0.0281),  # сдвиг 1.5 px
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_UpRight_Defence.png": Vector4(0.4844, 0.5891, 0.0672, 0.0203),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Up_Attack.png": Vector4(0.4594, 0.5641, 0.0719, 0.0328),  # сдвиг -4.0 px
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Up_Defence.png": Vector4(0.4656, 0.5750, 0.0719, 0.0219),  # сдвиг -2.0 px
	"res://assets/factions/humans/units/Black Units/Monk/Heal.png": Vector4(0.5000, 0.6484, 0.1510, 0.0495),  # сдвиг -0.0 px
	"res://assets/factions/humans/units/Black Units/Monk/Idle.png": Vector4(0.5026, 0.6458, 0.1510, 0.0521),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Black Units/Monk/Run.png": Vector4(0.5007, 0.6615, 0.1510, 0.0365),  # сдвиг 0.1 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Axe.png": Vector4(0.4902, 0.6641, 0.1016, 0.0391),  # сдвиг -3.4 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Gold.png": Vector4(0.5026, 0.6667, 0.1016, 0.0365),  # сдвиг -1.0 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Hammer.png": Vector4(0.5156, 0.6641, 0.1016, 0.0391),  # сдвиг 1.5 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Knife.png": Vector4(0.4987, 0.6641, 0.1016, 0.0391),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Meat.png": Vector4(0.5013, 0.6641, 0.1016, 0.0391),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Pickaxe.png": Vector4(0.4922, 0.6641, 0.1016, 0.0391),  # сдвиг -3.0 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Wood.png": Vector4(0.5052, 0.6641, 0.1016, 0.0391),  # сдвиг -0.5 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle.png": Vector4(0.4987, 0.6641, 0.1016, 0.0391),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Interact Axe.png": Vector4(0.5130, 0.6641, 0.1250, 0.0391),  # сдвиг -1.5 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Interact Hammer.png": Vector4(0.5208, 0.6693, 0.1094, 0.0339),  # сдвиг 1.0 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Interact Knife.png": Vector4(0.4987, 0.6641, 0.0990, 0.0391),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Interact Pickaxe.png": Vector4(0.5169, 0.6641, 0.1250, 0.0391),  # сдвиг -0.8 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Axe.png": Vector4(0.4961, 0.6615, 0.1042, 0.0417),  # сдвиг -2.8 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Gold.png": Vector4(0.5137, 0.6615, 0.1068, 0.0417),  # сдвиг 1.1 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Hammer.png": Vector4(0.5039, 0.6615, 0.1068, 0.0417),  # сдвиг -0.8 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Knife.png": Vector4(0.5013, 0.6615, 0.1068, 0.0417),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Meat.png": Vector4(0.5065, 0.6615, 0.1068, 0.0417),  # сдвиг -0.2 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Pickaxe.png": Vector4(0.4987, 0.6615, 0.1068, 0.0417),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Wood.png": Vector4(0.5078, 0.6615, 0.1068, 0.0417),  # сдвиг -0.0 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run.png": Vector4(0.5026, 0.6615, 0.1068, 0.0417),  # сдвиг -1.0 px
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run_Stone.png": Vector4(0.5137, 0.6615, 0.1068, 0.0417),  # сдвиг 1.1 px
	"res://assets/factions/humans/units/Black Units/Warrior/Warrior_Attack1.png": Vector4(0.4590, 0.6745, 0.1172, 0.0391),  # сдвиг -9.4 px
	"res://assets/factions/humans/units/Black Units/Warrior/Warrior_Attack2.png": Vector4(0.4635, 0.6771, 0.1276, 0.0365),  # сдвиг -4.5 px
	"res://assets/factions/humans/units/Black Units/Warrior/Warrior_Guard.png": Vector4(0.4961, 0.6771, 0.1172, 0.0365),  # сдвиг 2.8 px
	"res://assets/factions/humans/units/Black Units/Warrior/Warrior_Idle.png": Vector4(0.4831, 0.6797, 0.0938, 0.0339),  # сдвиг -5.2 px
	"res://assets/factions/humans/units/Black Units/Warrior/Warrior_Run.png": Vector4(0.4824, 0.6693, 0.1016, 0.0443),  # сдвиг -4.9 px
	"res://assets/factions/humans/units/Blue Units/Archer/Archer_Idle.png": Vector4(0.4863, 0.6719, 0.0911, 0.0365),  # сдвиг -2.1 px
	"res://assets/factions/humans/units/Blue Units/Archer/Archer_Run.png": Vector4(0.4844, 0.6719, 0.0938, 0.0365),  # сдвиг -3.0 px
	"res://assets/factions/humans/units/Blue Units/Archer/Archer_Shoot.png": Vector4(0.4557, 0.6719, 0.1042, 0.0365),  # сдвиг -5.5 px
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_DownRight_Attack.png": Vector4(0.5406, 0.6266, 0.0703, 0.0328),  # сдвиг 7.5 px
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_DownRight_Defence.png": Vector4(0.5203, 0.6188, 0.0625, 0.0219),  # сдвиг 4.5 px
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Down_Attack.png": Vector4(0.5188, 0.6422, 0.0625, 0.0391),  # сдвиг 3.0 px
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Down_Defence.png": Vector4(0.5156, 0.6234, 0.0625, 0.0203),  # сдвиг 2.0 px
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Idle.png": Vector4(0.4992, 0.6000, 0.0547, 0.0187),  # сдвиг 0.2 px
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Right_Attack.png": Vector4(0.5312, 0.6016, 0.0656, 0.0172),  # сдвиг 5.0 px
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Right_Defence.png": Vector4(0.5148, 0.6016, 0.0594, 0.0172),  # сдвиг 2.8 px
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Run.png": Vector4(0.5031, 0.6000, 0.0578, 0.0187),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_UpRight_Attack.png": Vector4(0.5031, 0.5781, 0.0797, 0.0281),  # сдвиг 1.5 px
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_UpRight_Defence.png": Vector4(0.4844, 0.5891, 0.0672, 0.0203),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Up_Attack.png": Vector4(0.4594, 0.5641, 0.0719, 0.0328),  # сдвиг -4.0 px
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Up_Defence.png": Vector4(0.4656, 0.5750, 0.0719, 0.0219),  # сдвиг -2.0 px
	"res://assets/factions/humans/units/Blue Units/Monk/Heal.png": Vector4(0.5000, 0.6484, 0.1510, 0.0495),  # сдвиг -0.0 px
	"res://assets/factions/humans/units/Blue Units/Monk/Idle.png": Vector4(0.5026, 0.6458, 0.1510, 0.0521),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Blue Units/Monk/Run.png": Vector4(0.5007, 0.6615, 0.1510, 0.0365),  # сдвиг 0.1 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Axe.png": Vector4(0.4902, 0.6641, 0.1016, 0.0391),  # сдвиг -3.4 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Gold.png": Vector4(0.5026, 0.6667, 0.1016, 0.0365),  # сдвиг -1.0 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Hammer.png": Vector4(0.5156, 0.6641, 0.1016, 0.0391),  # сдвиг 1.5 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Knife.png": Vector4(0.4987, 0.6641, 0.1016, 0.0391),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Meat.png": Vector4(0.5013, 0.6641, 0.1016, 0.0391),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Pickaxe.png": Vector4(0.4922, 0.6641, 0.1016, 0.0391),  # сдвиг -3.0 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Wood.png": Vector4(0.5052, 0.6641, 0.1016, 0.0391),  # сдвиг -0.5 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle.png": Vector4(0.4987, 0.6641, 0.1016, 0.0391),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Interact Axe.png": Vector4(0.5130, 0.6641, 0.1250, 0.0391),  # сдвиг -1.5 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Interact Hammer.png": Vector4(0.5208, 0.6693, 0.1094, 0.0339),  # сдвиг 1.0 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Interact Knife.png": Vector4(0.4987, 0.6641, 0.0990, 0.0391),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Interact Pickaxe.png": Vector4(0.5169, 0.6641, 0.1250, 0.0391),  # сдвиг -0.8 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Axe.png": Vector4(0.4961, 0.6615, 0.1042, 0.0417),  # сдвиг -2.8 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Gold.png": Vector4(0.5137, 0.6615, 0.1068, 0.0417),  # сдвиг 1.1 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Hammer.png": Vector4(0.5039, 0.6615, 0.1068, 0.0417),  # сдвиг -0.8 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Knife.png": Vector4(0.5013, 0.6615, 0.1068, 0.0417),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Meat.png": Vector4(0.5065, 0.6615, 0.1068, 0.0417),  # сдвиг -0.2 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Pickaxe.png": Vector4(0.4987, 0.6615, 0.1068, 0.0417),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Wood.png": Vector4(0.5078, 0.6615, 0.1068, 0.0417),  # сдвиг -0.0 px
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run.png": Vector4(0.5026, 0.6615, 0.1068, 0.0417),  # сдвиг -1.0 px
	"res://assets/factions/humans/units/Blue Units/Warrior/Warrior_Attack1.png": Vector4(0.4590, 0.6745, 0.1172, 0.0391),  # сдвиг -9.4 px
	"res://assets/factions/humans/units/Blue Units/Warrior/Warrior_Attack2.png": Vector4(0.4635, 0.6771, 0.1276, 0.0365),  # сдвиг -4.5 px
	"res://assets/factions/humans/units/Blue Units/Warrior/Warrior_Guard.png": Vector4(0.4961, 0.6771, 0.1172, 0.0365),  # сдвиг 2.8 px
	"res://assets/factions/humans/units/Blue Units/Warrior/Warrior_Idle.png": Vector4(0.4831, 0.6797, 0.0938, 0.0339),  # сдвиг -5.2 px
	"res://assets/factions/humans/units/Blue Units/Warrior/Warrior_Run.png": Vector4(0.4824, 0.6693, 0.1016, 0.0443),  # сдвиг -4.9 px
	"res://assets/factions/humans/units/Purple Units/Archer/Archer_Idle.png": Vector4(0.4863, 0.6719, 0.0911, 0.0365),  # сдвиг -2.1 px
	"res://assets/factions/humans/units/Purple Units/Archer/Archer_Run.png": Vector4(0.4844, 0.6719, 0.0938, 0.0365),  # сдвиг -3.0 px
	"res://assets/factions/humans/units/Purple Units/Archer/Archer_Shoot.png": Vector4(0.4557, 0.6719, 0.1042, 0.0365),  # сдвиг -5.5 px
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_DownRight_Attack.png": Vector4(0.5406, 0.6266, 0.0703, 0.0328),  # сдвиг 7.5 px
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_DownRight_Defence.png": Vector4(0.5203, 0.6188, 0.0625, 0.0219),  # сдвиг 4.5 px
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Down_Attack.png": Vector4(0.5188, 0.6422, 0.0625, 0.0391),  # сдвиг 3.0 px
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Down_Defence.png": Vector4(0.5156, 0.6234, 0.0625, 0.0203),  # сдвиг 2.0 px
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Idle.png": Vector4(0.4992, 0.6000, 0.0547, 0.0187),  # сдвиг 0.2 px
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Right_Attack.png": Vector4(0.5312, 0.6016, 0.0656, 0.0172),  # сдвиг 5.0 px
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Right_Defence.png": Vector4(0.5148, 0.6016, 0.0594, 0.0172),  # сдвиг 2.8 px
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Run.png": Vector4(0.5031, 0.6000, 0.0578, 0.0187),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_UpRight_Attack.png": Vector4(0.5031, 0.5781, 0.0797, 0.0281),  # сдвиг 1.5 px
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_UpRight_Defence.png": Vector4(0.4844, 0.5891, 0.0672, 0.0203),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Up_Attack.png": Vector4(0.4594, 0.5641, 0.0719, 0.0328),  # сдвиг -4.0 px
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Up_Defence.png": Vector4(0.4656, 0.5750, 0.0719, 0.0219),  # сдвиг -2.0 px
	"res://assets/factions/humans/units/Purple Units/Monk/Heal.png": Vector4(0.5000, 0.6484, 0.1510, 0.0495),  # сдвиг -0.0 px
	"res://assets/factions/humans/units/Purple Units/Monk/Idle.png": Vector4(0.5026, 0.6458, 0.1510, 0.0521),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Purple Units/Monk/Run.png": Vector4(0.5007, 0.6615, 0.1510, 0.0365),  # сдвиг 0.1 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Axe.png": Vector4(0.4902, 0.6641, 0.1016, 0.0391),  # сдвиг -3.4 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Gold.png": Vector4(0.5026, 0.6667, 0.1016, 0.0365),  # сдвиг -1.0 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Hammer.png": Vector4(0.5156, 0.6641, 0.1016, 0.0391),  # сдвиг 1.5 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Knife.png": Vector4(0.4987, 0.6641, 0.1016, 0.0391),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Meat.png": Vector4(0.5013, 0.6641, 0.1016, 0.0391),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Pickaxe.png": Vector4(0.4922, 0.6641, 0.1016, 0.0391),  # сдвиг -3.0 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Wood.png": Vector4(0.5052, 0.6641, 0.1016, 0.0391),  # сдвиг -0.5 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle.png": Vector4(0.4987, 0.6641, 0.1016, 0.0391),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Interact Axe.png": Vector4(0.5130, 0.6641, 0.1250, 0.0391),  # сдвиг -1.5 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Interact Hammer.png": Vector4(0.5208, 0.6693, 0.1094, 0.0339),  # сдвиг 1.0 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Interact Knife.png": Vector4(0.4987, 0.6641, 0.0990, 0.0391),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Interact Pickaxe.png": Vector4(0.5169, 0.6641, 0.1250, 0.0391),  # сдвиг -0.8 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Axe.png": Vector4(0.4961, 0.6615, 0.1042, 0.0417),  # сдвиг -2.8 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Gold.png": Vector4(0.5137, 0.6615, 0.1068, 0.0417),  # сдвиг 1.1 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Hammer.png": Vector4(0.5039, 0.6615, 0.1068, 0.0417),  # сдвиг -0.8 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Knife.png": Vector4(0.5013, 0.6615, 0.1068, 0.0417),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Meat.png": Vector4(0.5065, 0.6615, 0.1068, 0.0417),  # сдвиг -0.2 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Pickaxe.png": Vector4(0.4987, 0.6615, 0.1068, 0.0417),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Wood.png": Vector4(0.5078, 0.6615, 0.1068, 0.0417),  # сдвиг -0.0 px
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run.png": Vector4(0.5026, 0.6615, 0.1068, 0.0417),  # сдвиг -1.0 px
	"res://assets/factions/humans/units/Purple Units/Warrior/Warrior_Attack1.png": Vector4(0.4590, 0.6745, 0.1172, 0.0391),  # сдвиг -9.4 px
	"res://assets/factions/humans/units/Purple Units/Warrior/Warrior_Attack2.png": Vector4(0.4635, 0.6771, 0.1276, 0.0365),  # сдвиг -4.5 px
	"res://assets/factions/humans/units/Purple Units/Warrior/Warrior_Guard.png": Vector4(0.4961, 0.6771, 0.1172, 0.0365),  # сдвиг 2.8 px
	"res://assets/factions/humans/units/Purple Units/Warrior/Warrior_Idle.png": Vector4(0.4831, 0.6797, 0.0938, 0.0339),  # сдвиг -5.2 px
	"res://assets/factions/humans/units/Purple Units/Warrior/Warrior_Run.png": Vector4(0.4824, 0.6693, 0.1016, 0.0443),  # сдвиг -4.9 px
	"res://assets/factions/humans/units/Red Units/Archer/Archer_Idle.png": Vector4(0.4863, 0.6719, 0.0911, 0.0365),  # сдвиг -2.1 px
	"res://assets/factions/humans/units/Red Units/Archer/Archer_Run.png": Vector4(0.4844, 0.6719, 0.0938, 0.0365),  # сдвиг -3.0 px
	"res://assets/factions/humans/units/Red Units/Archer/Archer_Shoot.png": Vector4(0.4557, 0.6719, 0.1042, 0.0365),  # сдвиг -5.5 px
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_DownRight_Attack.png": Vector4(0.5406, 0.6266, 0.0703, 0.0328),  # сдвиг 7.5 px
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_DownRight_Defence.png": Vector4(0.5203, 0.6188, 0.0625, 0.0219),  # сдвиг 4.5 px
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Down_Attack.png": Vector4(0.5188, 0.6422, 0.0625, 0.0391),  # сдвиг 3.0 px
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Down_Defence.png": Vector4(0.5156, 0.6234, 0.0625, 0.0203),  # сдвиг 2.0 px
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Idle.png": Vector4(0.4992, 0.6000, 0.0547, 0.0187),  # сдвиг 0.2 px
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Right_Attack.png": Vector4(0.5312, 0.6016, 0.0656, 0.0172),  # сдвиг 5.0 px
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Right_Defence.png": Vector4(0.5148, 0.6016, 0.0594, 0.0172),  # сдвиг 2.8 px
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Run.png": Vector4(0.5031, 0.6000, 0.0578, 0.0187),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_UpRight_Attack.png": Vector4(0.5031, 0.5781, 0.0797, 0.0281),  # сдвиг 1.5 px
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_UpRight_Defence.png": Vector4(0.4844, 0.5891, 0.0672, 0.0203),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Up_Attack.png": Vector4(0.4594, 0.5641, 0.0719, 0.0328),  # сдвиг -4.0 px
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Up_Defence.png": Vector4(0.4656, 0.5750, 0.0719, 0.0219),  # сдвиг -2.0 px
	"res://assets/factions/humans/units/Red Units/Monk/Heal.png": Vector4(0.5000, 0.6484, 0.1510, 0.0495),  # сдвиг -0.0 px
	"res://assets/factions/humans/units/Red Units/Monk/Idle.png": Vector4(0.5026, 0.6458, 0.1510, 0.0521),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Red Units/Monk/Run.png": Vector4(0.5007, 0.6615, 0.1510, 0.0365),  # сдвиг 0.1 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Axe.png": Vector4(0.4902, 0.6641, 0.1016, 0.0391),  # сдвиг -3.4 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Gold.png": Vector4(0.5026, 0.6667, 0.1016, 0.0365),  # сдвиг -1.0 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Hammer.png": Vector4(0.5156, 0.6641, 0.1016, 0.0391),  # сдвиг 1.5 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Knife.png": Vector4(0.4987, 0.6641, 0.1016, 0.0391),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Meat.png": Vector4(0.5013, 0.6641, 0.1016, 0.0391),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Pickaxe.png": Vector4(0.4922, 0.6641, 0.1016, 0.0391),  # сдвиг -3.0 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Wood.png": Vector4(0.5052, 0.6641, 0.1016, 0.0391),  # сдвиг -0.5 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle.png": Vector4(0.4987, 0.6641, 0.1016, 0.0391),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Interact Axe.png": Vector4(0.5130, 0.6641, 0.1250, 0.0391),  # сдвиг -1.5 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Interact Hammer.png": Vector4(0.5208, 0.6693, 0.1094, 0.0339),  # сдвиг 1.0 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Interact Knife.png": Vector4(0.4987, 0.6641, 0.0990, 0.0391),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Interact Pickaxe.png": Vector4(0.5169, 0.6641, 0.1250, 0.0391),  # сдвиг -0.8 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Axe.png": Vector4(0.4961, 0.6615, 0.1042, 0.0417),  # сдвиг -2.8 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Gold.png": Vector4(0.5137, 0.6615, 0.1068, 0.0417),  # сдвиг 1.1 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Hammer.png": Vector4(0.5039, 0.6615, 0.1068, 0.0417),  # сдвиг -0.8 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Knife.png": Vector4(0.5013, 0.6615, 0.1068, 0.0417),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Meat.png": Vector4(0.5065, 0.6615, 0.1068, 0.0417),  # сдвиг -0.2 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Pickaxe.png": Vector4(0.4987, 0.6615, 0.1068, 0.0417),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Wood.png": Vector4(0.5078, 0.6615, 0.1068, 0.0417),  # сдвиг -0.0 px
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run.png": Vector4(0.5026, 0.6615, 0.1068, 0.0417),  # сдвиг -1.0 px
	"res://assets/factions/humans/units/Red Units/Warrior/Warrior_Attack1.png": Vector4(0.4590, 0.6745, 0.1172, 0.0391),  # сдвиг -9.4 px
	"res://assets/factions/humans/units/Red Units/Warrior/Warrior_Attack2.png": Vector4(0.4635, 0.6771, 0.1276, 0.0365),  # сдвиг -4.5 px
	"res://assets/factions/humans/units/Red Units/Warrior/Warrior_Guard.png": Vector4(0.4961, 0.6771, 0.1172, 0.0365),  # сдвиг 2.8 px
	"res://assets/factions/humans/units/Red Units/Warrior/Warrior_Idle.png": Vector4(0.4831, 0.6797, 0.0938, 0.0339),  # сдвиг -5.2 px
	"res://assets/factions/humans/units/Red Units/Warrior/Warrior_Run.png": Vector4(0.4824, 0.6693, 0.1016, 0.0443),  # сдвиг -4.9 px
	"res://assets/factions/humans/units/Yellow Units/Archer/Archer_Idle.png": Vector4(0.4863, 0.6719, 0.0911, 0.0365),  # сдвиг -2.1 px
	"res://assets/factions/humans/units/Yellow Units/Archer/Archer_Run.png": Vector4(0.4844, 0.6719, 0.0938, 0.0365),  # сдвиг -3.0 px
	"res://assets/factions/humans/units/Yellow Units/Archer/Archer_Shoot.png": Vector4(0.4557, 0.6719, 0.1042, 0.0365),  # сдвиг -5.5 px
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_DownRight_Attack.png": Vector4(0.5406, 0.6266, 0.0703, 0.0328),  # сдвиг 7.5 px
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_DownRight_Defence.png": Vector4(0.5203, 0.6188, 0.0625, 0.0219),  # сдвиг 4.5 px
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Down_Attack.png": Vector4(0.5188, 0.6422, 0.0625, 0.0391),  # сдвиг 3.0 px
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Down_Defence.png": Vector4(0.5156, 0.6234, 0.0625, 0.0203),  # сдвиг 2.0 px
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Idle.png": Vector4(0.4992, 0.6000, 0.0547, 0.0187),  # сдвиг 0.2 px
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Right_Attack.png": Vector4(0.5312, 0.6016, 0.0656, 0.0172),  # сдвиг 5.0 px
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Right_Defence.png": Vector4(0.5148, 0.6016, 0.0594, 0.0172),  # сдвиг 2.8 px
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Run.png": Vector4(0.5031, 0.6000, 0.0578, 0.0187),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_UpRight_Attack.png": Vector4(0.5031, 0.5781, 0.0797, 0.0281),  # сдвиг 1.5 px
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_UpRight_Defence.png": Vector4(0.4844, 0.5891, 0.0672, 0.0203),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Up_Attack.png": Vector4(0.4594, 0.5641, 0.0719, 0.0328),  # сдвиг -4.0 px
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Up_Defence.png": Vector4(0.4656, 0.5750, 0.0719, 0.0219),  # сдвиг -2.0 px
	"res://assets/factions/humans/units/Yellow Units/Monk/Heal.png": Vector4(0.5000, 0.6484, 0.1510, 0.0495),  # сдвиг -0.0 px
	"res://assets/factions/humans/units/Yellow Units/Monk/Idle.png": Vector4(0.5026, 0.6458, 0.1510, 0.0521),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/Yellow Units/Monk/Run.png": Vector4(0.5007, 0.6615, 0.1510, 0.0365),  # сдвиг 0.1 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Axe.png": Vector4(0.4902, 0.6641, 0.1016, 0.0391),  # сдвиг -3.4 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Gold.png": Vector4(0.5026, 0.6667, 0.1016, 0.0365),  # сдвиг -1.0 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Hammer.png": Vector4(0.5156, 0.6641, 0.1016, 0.0391),  # сдвиг 1.5 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Knife.png": Vector4(0.4987, 0.6641, 0.1016, 0.0391),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Meat.png": Vector4(0.5013, 0.6641, 0.1016, 0.0391),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Pickaxe.png": Vector4(0.4922, 0.6641, 0.1016, 0.0391),  # сдвиг -3.0 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Wood.png": Vector4(0.5052, 0.6641, 0.1016, 0.0391),  # сдвиг -0.5 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle.png": Vector4(0.4987, 0.6641, 0.1016, 0.0391),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Interact Axe.png": Vector4(0.5130, 0.6641, 0.1250, 0.0391),  # сдвиг -1.5 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Interact Hammer.png": Vector4(0.5208, 0.6693, 0.1094, 0.0339),  # сдвиг 1.0 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Interact Knife.png": Vector4(0.4987, 0.6641, 0.0990, 0.0391),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Interact Pickaxe.png": Vector4(0.5169, 0.6641, 0.1250, 0.0391),  # сдвиг -0.8 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Axe.png": Vector4(0.4961, 0.6615, 0.1042, 0.0417),  # сдвиг -2.8 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Gold.png": Vector4(0.5137, 0.6615, 0.1068, 0.0417),  # сдвиг 1.1 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Hammer.png": Vector4(0.5039, 0.6615, 0.1068, 0.0417),  # сдвиг -0.8 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Knife.png": Vector4(0.5013, 0.6615, 0.1068, 0.0417),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Meat.png": Vector4(0.5065, 0.6615, 0.1068, 0.0417),  # сдвиг -0.2 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Pickaxe.png": Vector4(0.4987, 0.6615, 0.1068, 0.0417),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Wood.png": Vector4(0.5078, 0.6615, 0.1068, 0.0417),  # сдвиг -0.0 px
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run.png": Vector4(0.5026, 0.6615, 0.1068, 0.0417),  # сдвиг -1.0 px
	"res://assets/factions/humans/units/Yellow Units/Warrior/Warrior_Attack1.png": Vector4(0.4590, 0.6745, 0.1172, 0.0391),  # сдвиг -9.4 px
	"res://assets/factions/humans/units/Yellow Units/Warrior/Warrior_Attack2.png": Vector4(0.4635, 0.6771, 0.1276, 0.0365),  # сдвиг -4.5 px
	"res://assets/factions/humans/units/Yellow Units/Warrior/Warrior_Guard.png": Vector4(0.4961, 0.6771, 0.1172, 0.0365),  # сдвиг 2.8 px
	"res://assets/factions/humans/units/Yellow Units/Warrior/Warrior_Idle.png": Vector4(0.4831, 0.6797, 0.0938, 0.0339),  # сдвиг -5.2 px
	"res://assets/factions/humans/units/Yellow Units/Warrior/Warrior_Run.png": Vector4(0.4824, 0.6693, 0.1016, 0.0443),  # сдвиг -4.9 px
	"res://assets/factions/humans/units/archer/Archer_Idle-Sheet.png": Vector4(0.4863, 0.6719, 0.0911, 0.0365),  # сдвиг -2.1 px
	"res://assets/factions/humans/units/archer/Archer_Shoot-Sheet.png": Vector4(0.4557, 0.6719, 0.1042, 0.0365),  # сдвиг -5.5 px
	"res://assets/factions/humans/units/archer/Archer_walk-Sheet.png": Vector4(0.4844, 0.6719, 0.0938, 0.0365),  # сдвиг -3.0 px
	"res://assets/factions/humans/units/soldier_pack/Warrior_Attack1.png": Vector4(0.4590, 0.6745, 0.1172, 0.0391),  # сдвиг -9.4 px
	"res://assets/factions/humans/units/soldier_pack/Warrior_Attack2.png": Vector4(0.4635, 0.6771, 0.1276, 0.0365),  # сдвиг -4.5 px
	"res://assets/factions/humans/units/soldier_pack/Warrior_Guard.png": Vector4(0.4961, 0.6771, 0.1172, 0.0365),  # сдвиг 2.8 px
	"res://assets/factions/humans/units/soldier_pack/Warrior_Idle.png": Vector4(0.4831, 0.6797, 0.0938, 0.0339),  # сдвиг -5.2 px
	"res://assets/factions/humans/units/soldier_pack/Warrior_Run.png": Vector4(0.4824, 0.6693, 0.1016, 0.0443),  # сдвиг -4.9 px
	"res://assets/factions/humans/units/spearman/Lancer_DownRight_Attack.png": Vector4(0.5406, 0.6266, 0.0703, 0.0328),  # сдвиг 7.5 px
	"res://assets/factions/humans/units/spearman/Lancer_DownRight_Defence.png": Vector4(0.5203, 0.6188, 0.0625, 0.0219),  # сдвиг 4.5 px
	"res://assets/factions/humans/units/spearman/Lancer_Down_Attack.png": Vector4(0.5188, 0.6422, 0.0625, 0.0391),  # сдвиг 3.0 px
	"res://assets/factions/humans/units/spearman/Lancer_Down_Defence.png": Vector4(0.5156, 0.6234, 0.0625, 0.0203),  # сдвиг 2.0 px
	"res://assets/factions/humans/units/spearman/Lancer_Idle.png": Vector4(0.4992, 0.6000, 0.0547, 0.0187),  # сдвиг 0.2 px
	"res://assets/factions/humans/units/spearman/Lancer_Right_Attack.png": Vector4(0.5312, 0.6016, 0.0656, 0.0172),  # сдвиг 5.0 px
	"res://assets/factions/humans/units/spearman/Lancer_Right_Defence.png": Vector4(0.5148, 0.6016, 0.0594, 0.0172),  # сдвиг 2.8 px
	"res://assets/factions/humans/units/spearman/Lancer_Run.png": Vector4(0.5031, 0.6000, 0.0578, 0.0187),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/spearman/Lancer_UpRight_Attack.png": Vector4(0.5031, 0.5781, 0.0797, 0.0281),  # сдвиг 1.5 px
	"res://assets/factions/humans/units/spearman/Lancer_UpRight_Defence.png": Vector4(0.4844, 0.5891, 0.0672, 0.0203),  # сдвиг 0.5 px
	"res://assets/factions/humans/units/spearman/Lancer_Up_Attack.png": Vector4(0.4594, 0.5641, 0.0719, 0.0328),  # сдвиг -4.0 px
	"res://assets/factions/humans/units/spearman/Lancer_Up_Defence.png": Vector4(0.4656, 0.5750, 0.0719, 0.0219),  # сдвиг -2.0 px
	"res://assets/factions/humans/units/worker/Pawn_Idle Axe.png": Vector4(0.4902, 0.6641, 0.1016, 0.0391),  # сдвиг -3.4 px
	"res://assets/factions/humans/units/worker/Pawn_Idle Gold.png": Vector4(0.5026, 0.6667, 0.1016, 0.0365),  # сдвиг -1.0 px
	"res://assets/factions/humans/units/worker/Pawn_Idle Hammer.png": Vector4(0.5156, 0.6641, 0.1016, 0.0391),  # сдвиг 1.5 px
	"res://assets/factions/humans/units/worker/Pawn_Idle Knife.png": Vector4(0.4987, 0.6641, 0.1016, 0.0391),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/worker/Pawn_Idle Meat.png": Vector4(0.5013, 0.6641, 0.1016, 0.0391),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/worker/Pawn_Idle Pickaxe.png": Vector4(0.4922, 0.6641, 0.1016, 0.0391),  # сдвиг -3.0 px
	"res://assets/factions/humans/units/worker/Pawn_Idle Wood.png": Vector4(0.5052, 0.6641, 0.1016, 0.0391),  # сдвиг -0.5 px
	"res://assets/factions/humans/units/worker/Pawn_Idle.png": Vector4(0.4987, 0.6641, 0.1016, 0.0391),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/worker/Pawn_Interact Axe.png": Vector4(0.5130, 0.6641, 0.1250, 0.0391),  # сдвиг -1.5 px
	"res://assets/factions/humans/units/worker/Pawn_Interact Hammer.png": Vector4(0.5208, 0.6693, 0.1094, 0.0339),  # сдвиг 1.0 px
	"res://assets/factions/humans/units/worker/Pawn_Interact Knife.png": Vector4(0.4987, 0.6641, 0.0990, 0.0391),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/worker/Pawn_Interact Pickaxe.png": Vector4(0.5169, 0.6641, 0.1250, 0.0391),  # сдвиг -0.8 px
	"res://assets/factions/humans/units/worker/Pawn_Run Axe.png": Vector4(0.4961, 0.6615, 0.1042, 0.0417),  # сдвиг -2.8 px
	"res://assets/factions/humans/units/worker/Pawn_Run Gold.png": Vector4(0.5137, 0.6615, 0.1068, 0.0417),  # сдвиг 1.1 px
	"res://assets/factions/humans/units/worker/Pawn_Run Hammer.png": Vector4(0.5039, 0.6615, 0.1068, 0.0417),  # сдвиг -0.8 px
	"res://assets/factions/humans/units/worker/Pawn_Run Knife.png": Vector4(0.5013, 0.6615, 0.1068, 0.0417),  # сдвиг -1.2 px
	"res://assets/factions/humans/units/worker/Pawn_Run Meat.png": Vector4(0.5065, 0.6615, 0.1068, 0.0417),  # сдвиг -0.2 px
	"res://assets/factions/humans/units/worker/Pawn_Run Pickaxe.png": Vector4(0.4987, 0.6615, 0.1068, 0.0417),  # сдвиг -1.8 px
	"res://assets/factions/humans/units/worker/Pawn_Run Wood.png": Vector4(0.5078, 0.6615, 0.1068, 0.0417),  # сдвиг -0.0 px
	"res://assets/factions/humans/units/worker/Pawn_Run.png": Vector4(0.5026, 0.6615, 0.1068, 0.0417),  # сдвиг -1.0 px
	"res://assets/factions/orc/Troll/Gnoll/Gnoll_Hit.png": Vector4(0.4440, 0.6458, 0.1276, 0.0573),  # сдвиг -4.2 px
	"res://assets/factions/orc/Troll/Gnoll/Gnoll_Idle.png": Vector4(0.5130, 0.6484, 0.1380, 0.0547),  # сдвиг 9.0 px
	"res://assets/factions/orc/Troll/Gnoll/Gnoll_Throw.png": Vector4(0.5156, 0.6432, 0.1536, 0.0599),  # сдвиг 7.5 px
	"res://assets/factions/orc/Troll/Gnoll/Gnoll_Walk.png": Vector4(0.5137, 0.6458, 0.1380, 0.0573),  # сдвиг 10.1 px
	"res://assets/factions/orc/Troll/Root Troll/Bones_01.png": Vector4(0.5391, 0.5000, 0.2891, 0.2188),  # сдвиг 2.0 px
	"res://assets/factions/orc/Troll/Root Troll/Bones_02.png": Vector4(0.4688, 0.5078, 0.1953, 0.1797),  # сдвиг -2.5 px
	"res://assets/factions/orc/Troll/Root Troll/Bones_03.png": Vector4(0.4922, 0.6172, 0.2891, 0.0859),  # сдвиг -2.0 px
	"res://assets/factions/orc/Troll/Troll_Attack.png": Vector4(0.5260, 0.7161, 0.1719, 0.0573),  # сдвиг 8.0 px
	"res://assets/factions/orc/Troll/Troll_ClubPart1.png": Vector4(0.4831, 0.6341, 0.1120, 0.0560),  # сдвиг -12.5 px
	"res://assets/factions/orc/Troll/Troll_ClubPart2.png": Vector4(0.4701, 0.5977, 0.0846, 0.0378),  # сдвиг -14.0 px
	"res://assets/factions/orc/Troll/Troll_Dead.png": Vector4(0.3796, 0.6589, 0.2604, 0.1120),  # сдвиг -12.2 px
	"res://assets/factions/orc/Troll/Troll_Idle.png": Vector4(0.4779, 0.7174, 0.1732, 0.0560),  # сдвиг -10.0 px
	"res://assets/factions/orc/Troll/Troll_Recovery.png": Vector4(0.4941, 0.7201, 0.1849, 0.0534),  # сдвиг -4.2 px
	"res://assets/factions/orc/Troll/Troll_Walk.png": Vector4(0.4837, 0.7161, 0.1758, 0.0573),  # сдвиг -7.8 px
	"res://assets/factions/orc/Troll/Troll_Windup.png": Vector4(0.5117, 0.7201, 0.1823, 0.0534),  # сдвиг 2.5 px
}

## Лист → центр ФИГУРЫ кадра 0 от центра кадра (доли): тень тела (CorpseRenderer._fig_uv)
const FIG := {
	"res://assets/factions/Goblin/Cannon/Cannon_Down.png": Vector2(0.0050, 0.0287),
	"res://assets/factions/Goblin/Cannon/Cannon_DownRight.png": Vector2(0.0273, 0.0164),
	"res://assets/factions/Goblin/Cannon/Cannon_Right.png": Vector2(0.0347, 0.0059),
	"res://assets/factions/Goblin/Cannon/Cannon_Up.png": Vector2(0.0046, 0.0574),
	"res://assets/factions/Goblin/Cannon/Cannon_UpRight.png": Vector2(0.0287, -0.0110),
	"res://assets/factions/Goblin/Goblins building/Goblin Hut.png": Vector2(-0.0484, 0.1238),
	"res://assets/factions/Goblin/Pig Rider_Attack.png": Vector2(-0.0278, -0.0586),
	"res://assets/factions/Goblin/Pig Rider_Idle.png": Vector2(-0.0081, -0.0563),
	"res://assets/factions/Goblin/Pig Rider_Run.png": Vector2(-0.0044, -0.0537),
	"res://assets/factions/Goblin/Spear Goblin_Attack Fast.png": Vector2(-0.0317, -0.0090),
	"res://assets/factions/Goblin/Spear Goblin_Attack Strong.png": Vector2(-0.0166, -0.0033),
	"res://assets/factions/Goblin/Spear Goblin_Idle.png": Vector2(-0.0078, 0.0004),
	"res://assets/factions/Goblin/Spear Goblin_Run.png": Vector2(0.0043, -0.0243),
	"res://assets/factions/humans/units/Black Units/Archer/Archer_Idle.png": Vector2(-0.0067, -0.0078),
	"res://assets/factions/humans/units/Black Units/Archer/Archer_Run.png": Vector2(-0.0118, -0.0031),
	"res://assets/factions/humans/units/Black Units/Archer/Archer_Shoot.png": Vector2(-0.0160, -0.0161),
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_DownRight_Attack.png": Vector2(0.0650, 0.0763),
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_DownRight_Defence.png": Vector2(0.0338, 0.0457),
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Down_Attack.png": Vector2(0.0135, 0.1097),
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Down_Defence.png": Vector2(0.0168, 0.0458),
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Idle.png": Vector2(-0.0153, -0.0309),
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Right_Attack.png": Vector2(0.0764, 0.0025),
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Right_Defence.png": Vector2(0.0362, -0.0036),
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Run.png": Vector2(-0.0052, -0.0347),
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_UpRight_Attack.png": Vector2(0.0404, -0.0431),
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_UpRight_Defence.png": Vector2(0.0052, -0.0244),
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Up_Attack.png": Vector2(-0.0296, -0.0612),
	"res://assets/factions/humans/units/Black Units/Lancer/Lancer_Up_Defence.png": Vector2(-0.0394, -0.0326),
	"res://assets/factions/humans/units/Black Units/Monk/Heal.png": Vector2(0.0060, 0.0177),
	"res://assets/factions/humans/units/Black Units/Monk/Idle.png": Vector2(0.0071, 0.0142),
	"res://assets/factions/humans/units/Black Units/Monk/Run.png": Vector2(0.0025, 0.0152),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Axe.png": Vector2(-0.0207, 0.0063),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Gold.png": Vector2(0.0081, 0.0065),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Hammer.png": Vector2(0.0150, 0.0083),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Knife.png": Vector2(0.0035, 0.0040),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Meat.png": Vector2(0.0071, -0.0225),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Pickaxe.png": Vector2(-0.0173, 0.0054),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle Wood.png": Vector2(0.0117, -0.0198),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Idle.png": Vector2(-0.0059, -0.0023),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Interact Axe.png": Vector2(-0.0254, -0.0038),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Interact Hammer.png": Vector2(0.0230, 0.0023),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Interact Knife.png": Vector2(-0.0085, -0.0120),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Interact Pickaxe.png": Vector2(-0.0221, -0.0083),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Axe.png": Vector2(-0.0107, -0.0074),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Gold.png": Vector2(0.0170, -0.0084),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Hammer.png": Vector2(0.0254, -0.0023),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Knife.png": Vector2(0.0128, -0.0106),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Meat.png": Vector2(0.0265, -0.0452),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Pickaxe.png": Vector2(-0.0081, -0.0105),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run Wood.png": Vector2(0.0181, -0.0259),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run.png": Vector2(0.0044, -0.0155),
	"res://assets/factions/humans/units/Black Units/Pawn/Pawn_Run_Stone.png": Vector2(0.0170, -0.0084),
	"res://assets/factions/humans/units/Black Units/Warrior/Warrior_Attack1.png": Vector2(-0.0421, -0.0274),
	"res://assets/factions/humans/units/Black Units/Warrior/Warrior_Attack2.png": Vector2(-0.0290, -0.0145),
	"res://assets/factions/humans/units/Black Units/Warrior/Warrior_Guard.png": Vector2(-0.0210, -0.0233),
	"res://assets/factions/humans/units/Black Units/Warrior/Warrior_Idle.png": Vector2(-0.0069, -0.0116),
	"res://assets/factions/humans/units/Black Units/Warrior/Warrior_Run.png": Vector2(-0.0096, -0.0020),
	"res://assets/factions/humans/units/Blue Units/Archer/Archer_Idle.png": Vector2(-0.0067, -0.0078),
	"res://assets/factions/humans/units/Blue Units/Archer/Archer_Run.png": Vector2(-0.0118, -0.0031),
	"res://assets/factions/humans/units/Blue Units/Archer/Archer_Shoot.png": Vector2(-0.0160, -0.0161),
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_DownRight_Attack.png": Vector2(0.0650, 0.0763),
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_DownRight_Defence.png": Vector2(0.0338, 0.0457),
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Down_Attack.png": Vector2(0.0135, 0.1097),
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Down_Defence.png": Vector2(0.0168, 0.0458),
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Idle.png": Vector2(-0.0153, -0.0309),
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Right_Attack.png": Vector2(0.0764, 0.0025),
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Right_Defence.png": Vector2(0.0362, -0.0036),
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Run.png": Vector2(-0.0052, -0.0347),
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_UpRight_Attack.png": Vector2(0.0404, -0.0431),
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_UpRight_Defence.png": Vector2(0.0052, -0.0244),
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Up_Attack.png": Vector2(-0.0296, -0.0612),
	"res://assets/factions/humans/units/Blue Units/Lancer/Lancer_Up_Defence.png": Vector2(-0.0394, -0.0326),
	"res://assets/factions/humans/units/Blue Units/Monk/Heal.png": Vector2(0.0060, 0.0177),
	"res://assets/factions/humans/units/Blue Units/Monk/Idle.png": Vector2(0.0071, 0.0142),
	"res://assets/factions/humans/units/Blue Units/Monk/Run.png": Vector2(0.0025, 0.0152),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Axe.png": Vector2(-0.0207, 0.0063),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Gold.png": Vector2(0.0081, 0.0065),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Hammer.png": Vector2(0.0150, 0.0083),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Knife.png": Vector2(0.0035, 0.0040),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Meat.png": Vector2(0.0071, -0.0225),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Pickaxe.png": Vector2(-0.0173, 0.0054),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle Wood.png": Vector2(0.0117, -0.0198),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Idle.png": Vector2(-0.0059, -0.0023),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Interact Axe.png": Vector2(-0.0254, -0.0038),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Interact Hammer.png": Vector2(0.0230, 0.0023),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Interact Knife.png": Vector2(-0.0085, -0.0120),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Interact Pickaxe.png": Vector2(-0.0221, -0.0083),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Axe.png": Vector2(-0.0107, -0.0074),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Gold.png": Vector2(0.0170, -0.0084),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Hammer.png": Vector2(0.0254, -0.0023),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Knife.png": Vector2(0.0128, -0.0106),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Meat.png": Vector2(0.0265, -0.0452),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Pickaxe.png": Vector2(-0.0081, -0.0105),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run Wood.png": Vector2(0.0181, -0.0259),
	"res://assets/factions/humans/units/Blue Units/Pawn/Pawn_Run.png": Vector2(0.0044, -0.0155),
	"res://assets/factions/humans/units/Blue Units/Warrior/Warrior_Attack1.png": Vector2(-0.0421, -0.0274),
	"res://assets/factions/humans/units/Blue Units/Warrior/Warrior_Attack2.png": Vector2(-0.0290, -0.0145),
	"res://assets/factions/humans/units/Blue Units/Warrior/Warrior_Guard.png": Vector2(-0.0210, -0.0233),
	"res://assets/factions/humans/units/Blue Units/Warrior/Warrior_Idle.png": Vector2(-0.0069, -0.0116),
	"res://assets/factions/humans/units/Blue Units/Warrior/Warrior_Run.png": Vector2(-0.0096, -0.0020),
	"res://assets/factions/humans/units/Purple Units/Archer/Archer_Idle.png": Vector2(-0.0067, -0.0078),
	"res://assets/factions/humans/units/Purple Units/Archer/Archer_Run.png": Vector2(-0.0118, -0.0031),
	"res://assets/factions/humans/units/Purple Units/Archer/Archer_Shoot.png": Vector2(-0.0160, -0.0161),
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_DownRight_Attack.png": Vector2(0.0650, 0.0763),
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_DownRight_Defence.png": Vector2(0.0338, 0.0457),
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Down_Attack.png": Vector2(0.0135, 0.1097),
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Down_Defence.png": Vector2(0.0168, 0.0458),
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Idle.png": Vector2(-0.0153, -0.0309),
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Right_Attack.png": Vector2(0.0764, 0.0025),
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Right_Defence.png": Vector2(0.0362, -0.0036),
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Run.png": Vector2(-0.0052, -0.0347),
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_UpRight_Attack.png": Vector2(0.0404, -0.0431),
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_UpRight_Defence.png": Vector2(0.0052, -0.0244),
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Up_Attack.png": Vector2(-0.0296, -0.0612),
	"res://assets/factions/humans/units/Purple Units/Lancer/Lancer_Up_Defence.png": Vector2(-0.0394, -0.0326),
	"res://assets/factions/humans/units/Purple Units/Monk/Heal.png": Vector2(0.0060, 0.0177),
	"res://assets/factions/humans/units/Purple Units/Monk/Idle.png": Vector2(0.0071, 0.0142),
	"res://assets/factions/humans/units/Purple Units/Monk/Run.png": Vector2(0.0025, 0.0152),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Axe.png": Vector2(-0.0207, 0.0063),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Gold.png": Vector2(0.0081, 0.0065),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Hammer.png": Vector2(0.0150, 0.0083),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Knife.png": Vector2(0.0035, 0.0040),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Meat.png": Vector2(0.0071, -0.0225),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Pickaxe.png": Vector2(-0.0173, 0.0054),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle Wood.png": Vector2(0.0117, -0.0198),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Idle.png": Vector2(-0.0059, -0.0023),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Interact Axe.png": Vector2(-0.0254, -0.0038),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Interact Hammer.png": Vector2(0.0230, 0.0023),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Interact Knife.png": Vector2(-0.0085, -0.0120),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Interact Pickaxe.png": Vector2(-0.0221, -0.0083),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Axe.png": Vector2(-0.0107, -0.0074),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Gold.png": Vector2(0.0170, -0.0084),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Hammer.png": Vector2(0.0254, -0.0023),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Knife.png": Vector2(0.0128, -0.0106),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Meat.png": Vector2(0.0265, -0.0452),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Pickaxe.png": Vector2(-0.0081, -0.0105),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run Wood.png": Vector2(0.0181, -0.0259),
	"res://assets/factions/humans/units/Purple Units/Pawn/Pawn_Run.png": Vector2(0.0044, -0.0155),
	"res://assets/factions/humans/units/Purple Units/Warrior/Warrior_Attack1.png": Vector2(-0.0421, -0.0274),
	"res://assets/factions/humans/units/Purple Units/Warrior/Warrior_Attack2.png": Vector2(-0.0290, -0.0145),
	"res://assets/factions/humans/units/Purple Units/Warrior/Warrior_Guard.png": Vector2(-0.0210, -0.0233),
	"res://assets/factions/humans/units/Purple Units/Warrior/Warrior_Idle.png": Vector2(-0.0069, -0.0116),
	"res://assets/factions/humans/units/Purple Units/Warrior/Warrior_Run.png": Vector2(-0.0096, -0.0020),
	"res://assets/factions/humans/units/Red Units/Archer/Archer_Idle.png": Vector2(-0.0067, -0.0078),
	"res://assets/factions/humans/units/Red Units/Archer/Archer_Run.png": Vector2(-0.0118, -0.0031),
	"res://assets/factions/humans/units/Red Units/Archer/Archer_Shoot.png": Vector2(-0.0160, -0.0161),
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_DownRight_Attack.png": Vector2(0.0650, 0.0763),
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_DownRight_Defence.png": Vector2(0.0338, 0.0457),
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Down_Attack.png": Vector2(0.0135, 0.1097),
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Down_Defence.png": Vector2(0.0168, 0.0458),
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Idle.png": Vector2(-0.0153, -0.0309),
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Right_Attack.png": Vector2(0.0764, 0.0025),
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Right_Defence.png": Vector2(0.0362, -0.0036),
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Run.png": Vector2(-0.0052, -0.0347),
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_UpRight_Attack.png": Vector2(0.0404, -0.0431),
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_UpRight_Defence.png": Vector2(0.0052, -0.0244),
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Up_Attack.png": Vector2(-0.0296, -0.0612),
	"res://assets/factions/humans/units/Red Units/Lancer/Lancer_Up_Defence.png": Vector2(-0.0394, -0.0326),
	"res://assets/factions/humans/units/Red Units/Monk/Heal.png": Vector2(0.0060, 0.0177),
	"res://assets/factions/humans/units/Red Units/Monk/Idle.png": Vector2(0.0071, 0.0142),
	"res://assets/factions/humans/units/Red Units/Monk/Run.png": Vector2(0.0025, 0.0152),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Axe.png": Vector2(-0.0207, 0.0063),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Gold.png": Vector2(0.0081, 0.0065),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Hammer.png": Vector2(0.0150, 0.0083),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Knife.png": Vector2(0.0035, 0.0040),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Meat.png": Vector2(0.0071, -0.0225),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Pickaxe.png": Vector2(-0.0173, 0.0054),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle Wood.png": Vector2(0.0117, -0.0198),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Idle.png": Vector2(-0.0059, -0.0023),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Interact Axe.png": Vector2(-0.0254, -0.0038),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Interact Hammer.png": Vector2(0.0230, 0.0023),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Interact Knife.png": Vector2(-0.0085, -0.0120),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Interact Pickaxe.png": Vector2(-0.0221, -0.0083),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Axe.png": Vector2(-0.0107, -0.0074),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Gold.png": Vector2(0.0170, -0.0084),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Hammer.png": Vector2(0.0254, -0.0023),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Knife.png": Vector2(0.0128, -0.0106),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Meat.png": Vector2(0.0265, -0.0452),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Pickaxe.png": Vector2(-0.0081, -0.0105),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run Wood.png": Vector2(0.0181, -0.0259),
	"res://assets/factions/humans/units/Red Units/Pawn/Pawn_Run.png": Vector2(0.0044, -0.0155),
	"res://assets/factions/humans/units/Red Units/Warrior/Warrior_Attack1.png": Vector2(-0.0421, -0.0274),
	"res://assets/factions/humans/units/Red Units/Warrior/Warrior_Attack2.png": Vector2(-0.0290, -0.0145),
	"res://assets/factions/humans/units/Red Units/Warrior/Warrior_Guard.png": Vector2(-0.0210, -0.0233),
	"res://assets/factions/humans/units/Red Units/Warrior/Warrior_Idle.png": Vector2(-0.0069, -0.0116),
	"res://assets/factions/humans/units/Red Units/Warrior/Warrior_Run.png": Vector2(-0.0096, -0.0020),
	"res://assets/factions/humans/units/Yellow Units/Archer/Archer_Idle.png": Vector2(-0.0067, -0.0078),
	"res://assets/factions/humans/units/Yellow Units/Archer/Archer_Run.png": Vector2(-0.0118, -0.0031),
	"res://assets/factions/humans/units/Yellow Units/Archer/Archer_Shoot.png": Vector2(-0.0160, -0.0161),
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_DownRight_Attack.png": Vector2(0.0650, 0.0763),
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_DownRight_Defence.png": Vector2(0.0338, 0.0457),
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Down_Attack.png": Vector2(0.0135, 0.1097),
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Down_Defence.png": Vector2(0.0168, 0.0458),
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Idle.png": Vector2(-0.0153, -0.0309),
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Right_Attack.png": Vector2(0.0764, 0.0025),
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Right_Defence.png": Vector2(0.0362, -0.0036),
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Run.png": Vector2(-0.0052, -0.0347),
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_UpRight_Attack.png": Vector2(0.0404, -0.0431),
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_UpRight_Defence.png": Vector2(0.0052, -0.0244),
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Up_Attack.png": Vector2(-0.0296, -0.0612),
	"res://assets/factions/humans/units/Yellow Units/Lancer/Lancer_Up_Defence.png": Vector2(-0.0394, -0.0326),
	"res://assets/factions/humans/units/Yellow Units/Monk/Heal.png": Vector2(0.0060, 0.0177),
	"res://assets/factions/humans/units/Yellow Units/Monk/Idle.png": Vector2(0.0071, 0.0142),
	"res://assets/factions/humans/units/Yellow Units/Monk/Run.png": Vector2(0.0025, 0.0152),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Axe.png": Vector2(-0.0207, 0.0063),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Gold.png": Vector2(0.0081, 0.0065),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Hammer.png": Vector2(0.0150, 0.0083),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Knife.png": Vector2(0.0035, 0.0040),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Meat.png": Vector2(0.0071, -0.0225),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Pickaxe.png": Vector2(-0.0173, 0.0054),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle Wood.png": Vector2(0.0117, -0.0198),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Idle.png": Vector2(-0.0059, -0.0023),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Interact Axe.png": Vector2(-0.0254, -0.0038),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Interact Hammer.png": Vector2(0.0230, 0.0023),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Interact Knife.png": Vector2(-0.0085, -0.0120),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Interact Pickaxe.png": Vector2(-0.0221, -0.0083),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Axe.png": Vector2(-0.0107, -0.0074),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Gold.png": Vector2(0.0170, -0.0084),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Hammer.png": Vector2(0.0254, -0.0023),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Knife.png": Vector2(0.0128, -0.0106),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Meat.png": Vector2(0.0265, -0.0452),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Pickaxe.png": Vector2(-0.0081, -0.0105),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run Wood.png": Vector2(0.0181, -0.0259),
	"res://assets/factions/humans/units/Yellow Units/Pawn/Pawn_Run.png": Vector2(0.0044, -0.0155),
	"res://assets/factions/humans/units/Yellow Units/Warrior/Warrior_Attack1.png": Vector2(-0.0421, -0.0274),
	"res://assets/factions/humans/units/Yellow Units/Warrior/Warrior_Attack2.png": Vector2(-0.0290, -0.0145),
	"res://assets/factions/humans/units/Yellow Units/Warrior/Warrior_Guard.png": Vector2(-0.0210, -0.0233),
	"res://assets/factions/humans/units/Yellow Units/Warrior/Warrior_Idle.png": Vector2(-0.0069, -0.0116),
	"res://assets/factions/humans/units/Yellow Units/Warrior/Warrior_Run.png": Vector2(-0.0096, -0.0020),
	"res://assets/factions/humans/units/archer/Archer_Idle-Sheet.png": Vector2(-0.0067, -0.0078),
	"res://assets/factions/humans/units/archer/Archer_Shoot-Sheet.png": Vector2(-0.0160, -0.0161),
	"res://assets/factions/humans/units/archer/Archer_walk-Sheet.png": Vector2(-0.0118, -0.0031),
	"res://assets/factions/humans/units/soldier_pack/Warrior_Attack1.png": Vector2(-0.0421, -0.0274),
	"res://assets/factions/humans/units/soldier_pack/Warrior_Attack2.png": Vector2(-0.0290, -0.0145),
	"res://assets/factions/humans/units/soldier_pack/Warrior_Guard.png": Vector2(-0.0210, -0.0233),
	"res://assets/factions/humans/units/soldier_pack/Warrior_Idle.png": Vector2(-0.0069, -0.0116),
	"res://assets/factions/humans/units/soldier_pack/Warrior_Run.png": Vector2(-0.0096, -0.0020),
	"res://assets/factions/humans/units/spearman/Lancer_DownRight_Attack.png": Vector2(0.0650, 0.0763),
	"res://assets/factions/humans/units/spearman/Lancer_DownRight_Defence.png": Vector2(0.0338, 0.0457),
	"res://assets/factions/humans/units/spearman/Lancer_Down_Attack.png": Vector2(0.0135, 0.1097),
	"res://assets/factions/humans/units/spearman/Lancer_Down_Defence.png": Vector2(0.0168, 0.0458),
	"res://assets/factions/humans/units/spearman/Lancer_Idle.png": Vector2(-0.0153, -0.0309),
	"res://assets/factions/humans/units/spearman/Lancer_Right_Attack.png": Vector2(0.0764, 0.0025),
	"res://assets/factions/humans/units/spearman/Lancer_Right_Defence.png": Vector2(0.0362, -0.0036),
	"res://assets/factions/humans/units/spearman/Lancer_Run.png": Vector2(-0.0052, -0.0347),
	"res://assets/factions/humans/units/spearman/Lancer_UpRight_Attack.png": Vector2(0.0404, -0.0431),
	"res://assets/factions/humans/units/spearman/Lancer_UpRight_Defence.png": Vector2(0.0052, -0.0244),
	"res://assets/factions/humans/units/spearman/Lancer_Up_Attack.png": Vector2(-0.0296, -0.0612),
	"res://assets/factions/humans/units/spearman/Lancer_Up_Defence.png": Vector2(-0.0394, -0.0326),
	"res://assets/factions/humans/units/worker/Pawn_Idle Axe.png": Vector2(-0.0207, 0.0063),
	"res://assets/factions/humans/units/worker/Pawn_Idle Gold.png": Vector2(0.0081, 0.0065),
	"res://assets/factions/humans/units/worker/Pawn_Idle Hammer.png": Vector2(0.0150, 0.0083),
	"res://assets/factions/humans/units/worker/Pawn_Idle Knife.png": Vector2(0.0035, 0.0040),
	"res://assets/factions/humans/units/worker/Pawn_Idle Meat.png": Vector2(0.0071, -0.0225),
	"res://assets/factions/humans/units/worker/Pawn_Idle Pickaxe.png": Vector2(-0.0173, 0.0054),
	"res://assets/factions/humans/units/worker/Pawn_Idle Wood.png": Vector2(0.0117, -0.0198),
	"res://assets/factions/humans/units/worker/Pawn_Idle.png": Vector2(-0.0059, -0.0023),
	"res://assets/factions/humans/units/worker/Pawn_Interact Axe.png": Vector2(-0.0254, -0.0038),
	"res://assets/factions/humans/units/worker/Pawn_Interact Hammer.png": Vector2(0.0230, 0.0023),
	"res://assets/factions/humans/units/worker/Pawn_Interact Knife.png": Vector2(-0.0085, -0.0120),
	"res://assets/factions/humans/units/worker/Pawn_Interact Pickaxe.png": Vector2(-0.0221, -0.0083),
	"res://assets/factions/humans/units/worker/Pawn_Run Axe.png": Vector2(-0.0107, -0.0074),
	"res://assets/factions/humans/units/worker/Pawn_Run Gold.png": Vector2(0.0170, -0.0084),
	"res://assets/factions/humans/units/worker/Pawn_Run Hammer.png": Vector2(0.0254, -0.0023),
	"res://assets/factions/humans/units/worker/Pawn_Run Knife.png": Vector2(0.0128, -0.0106),
	"res://assets/factions/humans/units/worker/Pawn_Run Meat.png": Vector2(0.0265, -0.0452),
	"res://assets/factions/humans/units/worker/Pawn_Run Pickaxe.png": Vector2(-0.0081, -0.0105),
	"res://assets/factions/humans/units/worker/Pawn_Run Wood.png": Vector2(0.0181, -0.0259),
	"res://assets/factions/humans/units/worker/Pawn_Run.png": Vector2(0.0044, -0.0155),
	"res://assets/factions/orc/Troll/Gnoll/Gnoll_Hit.png": Vector2(-0.0546, -0.0848),
	"res://assets/factions/orc/Troll/Gnoll/Gnoll_Idle.png": Vector2(0.0096, -0.0284),
	"res://assets/factions/orc/Troll/Gnoll/Gnoll_Throw.png": Vector2(0.0228, 0.0002),
	"res://assets/factions/orc/Troll/Gnoll/Gnoll_Walk.png": Vector2(0.0051, -0.0405),
	"res://assets/factions/orc/Troll/Root Troll/Bones_01.png": Vector2(0.0088, 0.0141),
	"res://assets/factions/orc/Troll/Root Troll/Bones_02.png": Vector2(-0.0213, -0.0043),
	"res://assets/factions/orc/Troll/Root Troll/Bones_03.png": Vector2(0.0031, -0.0199),
	"res://assets/factions/orc/Troll/Troll_Attack.png": Vector2(0.0165, -0.0087),
	"res://assets/factions/orc/Troll/Troll_ClubPart1.png": Vector2(0.0006, -0.0268),
	"res://assets/factions/orc/Troll/Troll_ClubPart2.png": Vector2(-0.0285, -0.0368),
	"res://assets/factions/orc/Troll/Troll_Dead.png": Vector2(-0.0290, 0.0427),
	"res://assets/factions/orc/Troll/Troll_Idle.png": Vector2(-0.0217, 0.0088),
	"res://assets/factions/orc/Troll/Troll_Recovery.png": Vector2(-0.0078, 0.0232),
	"res://assets/factions/orc/Troll/Troll_Walk.png": Vector2(-0.0012, 0.0009),
	"res://assets/factions/orc/Troll/Troll_Windup.png": Vector2(-0.0052, 0.0080),
}
