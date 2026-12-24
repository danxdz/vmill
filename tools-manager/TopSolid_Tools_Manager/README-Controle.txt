Inspection table offline preview / TEST
Copy the two Build-DraftingControl files into the existing Tools Manager folder.
Drag Drafting-dimensions.json onto Build-DraftingControl.cmd.
The script uses the existing portable CAD Python runtime and makes a new Controle-cotes-TEST directory next to the input JSON. It refuses to overwrite an existing output directory.
Outputs: JSON with source cells and provenance, semicolon-separated CSV, standalone HTML with 3 temporary measurement inputs. HTML inputs are not saved; print if needed. No TopSolid API or changes to the drawing.
Only the six-column native table layout seen in the P606455 audit is supported. Confirm table layout, displayed values and limits against the drawing before inspection use. Missing tolerances and unsupported text remain unresolved. No fit or general tolerances are inferred. Columns 5 and 6 are preserved raw. No association to a native dimension element or operation is inferred. This is not yet a configured Excel workbook or integrated Dossier page.
