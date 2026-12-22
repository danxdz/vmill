import { useState, useCallback } from 'react';
import { ArmScene } from './ArmScene';

interface JointValues {
  base: number;
  shoulder: number;
  elbow: number;
  wrist: number;
}

const JOINT_LIMITS = {
  base: { min: 0, max: 200 },
  shoulder: { min: 0, max: 200 },
  elbow: { min: 0, max: 200 },
  wrist: { min: 0, max: 200 },
};

export default function ArmSlidersModule() {
  const [joints, setJoints] = useState<JointValues>({
    base: 100,
    shoulder: 100,
    elbow: 100,
    wrist: 100,
  });


  // Touch gesture sync for base/shoulder
  const setBase = useCallback((v: number) => setJoints(j => ({ ...j, base: v })), []);
  const setShoulder = useCallback((v: number) => setJoints(j => ({ ...j, shoulder: v })), []);
  const handleChange = (joint: keyof JointValues, value: number) => {
    setJoints((prev) => ({ ...prev, [joint]: value }));
  };

  return (
    <div style={{ padding: 8, maxWidth: 600, margin: '0 auto' }}>
      <h3 style={{ fontSize: 22, marginBottom: 18 }}>Arm Joint Sliders</h3>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 18 }}>
        {Object.keys(joints).map((joint) => (
          <div key={joint} style={{ marginBottom: 0 }}>
            <label style={{ display: 'block', marginBottom: 6, fontSize: 16, fontWeight: 500 }}>
              {joint.charAt(0).toUpperCase() + joint.slice(1)}: <span style={{ fontFamily: 'monospace' }}>{joints[joint as keyof JointValues]}</span>
            </label>
            <input
              type="range"
              min={JOINT_LIMITS[joint as keyof JointValues].min}
              max={JOINT_LIMITS[joint as keyof JointValues].max}
              value={joints[joint as keyof JointValues]}
              onChange={(e) => handleChange(joint as keyof JointValues, Number(e.target.value))}
              style={{ width: '100%', height: 32, accentColor: '#349ad8', touchAction: 'none' }}
            />
          </div>
        ))}
      </div>
      <div style={{ margin: '24px 0 0 0' }}>
        <ArmScene {...joints} />
      </div>
      {/* Touch gesture sync for base/shoulder */}
      <script dangerouslySetInnerHTML={{
        __html: `window.armSetBase = ${setBase.toString()}; window.armSetShoulder = ${setShoulder.toString()};`
      }} />
    </div>
  );
}
