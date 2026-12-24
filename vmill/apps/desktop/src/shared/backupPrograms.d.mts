export function isBackupProgram(path:string):boolean;
export function backupProgramFiles(files:Record<string,string>,selected?:string):Record<string,string>;
export function readBackupFiles(list:FileList|Iterable<File>):Promise<{files:Record<string,string>;skipped:number}>;
