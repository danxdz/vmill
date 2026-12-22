import React from 'react';
import { createRoot } from 'react-dom/client';
import ArmSlidersModule from './ArmSlidersModule';

const root = createRoot(document.getElementById('root')!);
root.render(
  <React.StrictMode>
    <ArmSlidersModule />
  </React.StrictMode>
);
