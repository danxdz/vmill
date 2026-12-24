import sys,unittest
from pathlib import Path
base=Path(__file__).resolve().parents[1];sys.path.insert(0,str(base/'CadBackend'))
from assemble_vmill_scene import same_solid,joint_pose,close
from OCP.BRepPrimAPI import BRepPrimAPI_MakeBox
from OCP.gp import gp_Pnt
class SceneTests(unittest.TestCase):
 def test_equal_breps_and_tiny_shift_not_confused(self):
  a=BRepPrimAPI_MakeBox(10,20,30).Shape();b=BRepPrimAPI_MakeBox(10,20,30).Shape()
  shifted=BRepPrimAPI_MakeBox(gp_Pnt(.001,0,0),10,20,30).Shape()
  self.assertTrue(same_solid(a,b));self.assertFalse(same_solid(a,shifted))
 def test_opposite_spindle_directions_at_zero_have_same_pose(self):
  a=dict(kind='Revolute',direction=[0,0,1],pivot_mm=[0,0,0],initial=0)
  b={**a,'direction':[0,0,-1]};self.assertTrue(close(joint_pose(a),joint_pose(b)))
  b['initial']=10;self.assertFalse(close(joint_pose(a),joint_pose(b)))
 def test_linear_pose_changes_are_rejected(self):
  a=dict(kind='Prismatic',direction=[1,0,0],initial=372)
  self.assertFalse(close(joint_pose(a),joint_pose({**a,'initial':373})))
if __name__=='__main__':unittest.main()
