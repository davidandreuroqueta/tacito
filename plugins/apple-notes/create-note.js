function run(argv) {
  const folderName = argv[0];
  const body = argv[1];
  const notes = Application("Notes");
  const account = notes.defaultAccount();
  let folder = account.folders.whose({ name: folderName })()[0];
  if (!folder) {
    folder = notes.Folder({ name: folderName });
    account.folders.push(folder);
    folder = account.folders.whose({ name: folderName })()[0];
  }
  const note = notes.Note({ body: body });
  folder.notes.push(note);
  return note.id();
}
