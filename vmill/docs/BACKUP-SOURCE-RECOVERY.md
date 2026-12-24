# Backup source recovery

The older Downloads/new source offers axis-library and work-zero UX ideas; its visual-only axis inversion and WCS-based physical pose calculation must not replace the Rust machine pose.

The supplied sources_machine folder contains B500 material, not CTX geometry. JOB files route main programs to channels. Readable cycles distinguish prepared/active tools, tool holders and magazine locations. Index.ini workpiece offsets and sentinel values do not establish machine travel limits.

Open backup now preserves relative paths. Select a workpiece program or JOB in the existing Backup programs selector. Controller preview uses that workpiece's programs plus common readable SPF cycles outside other WPD folders. Search priority is local workpiece, CUS.DIR, CMA.DIR, CST.DIR, then other common cycles. Conflicting names at the same priority produce an explicit error. The full inventory and selected program path survive saving the controller setup.

No machine offsets, limits or positions are inferred from INI files. This change does not add unsupported Siemens instructions, PLC behavior or a full controller emulator. It adds no dependency, panel or add-in.
