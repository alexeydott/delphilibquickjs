// Run with the original c-smile/quickjspp executable in a fresh directory.
import * as Storage from "storage";
const db = Storage.open(scriptArgs[1]);
if (!db || db.root) throw Error("expected a fresh database");
const person = {name: "Ada", score: 73};
const index = db.createIndex("integer");
index.set(7, person);
db.root = {person, items: [person], index};
db.commit();
db.close();
