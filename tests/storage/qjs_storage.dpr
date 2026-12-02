program qjs_storage;
{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.IOUtils, System.Classes, System.SyncObjs,
  QuickJS in '..\..\src\QuickJS.pas',
  QuickJS.TestThreads in '..\QuickJS.TestThreads.pas';

function NewContext(const FileName: string): IJSContext;
var
  storage: IJSStorage;
begin
  Result := QuickJSFactory.NewRuntime.NewContext;
  if not Supports(Result, IJSStorage, storage) then raise Exception.Create('Missing IJSStorage');
  storage.Install;
  storage.Install;
  Result.SetGlobalString('path', FileName);
  Result.EvalModule('import * as s from "storage"; globalThis.Storage = s;');
  Result.Eval('globalThis.check=(b,msg)=>{if(!b)throw Error(msg)}; ' +
    'globalThis.throws=(f)=>{try{f();return false}catch{return true}};' +
    'class Person { label(){return this.name} }');
end;

procedure WriteDatabase(const FileName: string);
var
  ctx: IJSContext;
begin
  ctx := NewContext(FileName);
  ctx.Eval('let db=Storage.open(path); check(db,"open for write "+path); check(db.root===null,"empty root");' +
    'let person=new Person(); person.name="Ada"; person.self=person;' +
    'let i=db.createIndex("integer"), labels=db.createIndex("string",false);' +
    'let other={name:"Bob"}; check(i.set(7,person),"insert");' +
    'check(!i.set(7,other),"duplicate"); check(i.set(9,other),"second");' +
    'labels.set("A",person); labels.set("A",other);' +
    'db.root={person, other, i, labels, items:[person, other], stamp:new Date(-123456789),' +
    'large:9223372036854775807n,empty:"",missing:undefined,zero:null,bytes:new Uint8Array([0,255]).buffer};' +
    'db.commit(); db.root.person.name="Ada L";');
  ctx.Runtime.RunGC;
  ctx.Eval('check(db.root.person===person && db.root.items[0]===person,"identity after GC");' +
    'db.root.person.name="Ada L"; check(Storage.open(path)===null,"exclusive writer");');
end;

procedure ReadDatabase(const FileName: string);
var
  ctx: IJSContext;
begin
  ctx := NewContext(FileName);
  ctx.Eval('let db=Storage.open(path); check(db,"reopen "+path); let root=db.root; let i=root.i;' +
    'check(root.person.label()==="Ada L","prototype and commit");' +
    'check(root.person.self===root.person && root.items[0]===root.person,"object identity");' +
    'check(root.missing===undefined && root.empty==="" && root.zero===null,"scalar distinctions");' +
    'check(root.large===9223372036854775807n && +root.stamp===-123456789,"numeric fields");' +
    'check(new Uint8Array(root.bytes)[1]===255,"binary");' +
    'check(i.unique && i.type==="integer" && i.length===2 && i.get(7)===root.person,"index");' +
    'check([...i].length===2 && [...i.select(null,9,false,true,false)][0]===root.person,"range");' +
    'check(root.labels.get("A").length===2 && root.labels.delete("A",root.other),"multi-index");' +
    'check(i.delete(7) && !i.delete(7) && i.get(7)===null,"delete");' +
    'check(throws(()=>i.get("7")),"wrong key"); i.clear(); check(!i.length,"clear");' +
    'let otherDB=Storage.open(path+".other"); check(throws(()=>otherDB.root=root),"cross database"); otherDB.close();' +
    'db.close(); check(root.items[1]===root.other && throws(()=>i.get(9)),"detached objects");');
  ctx.Eval('let ro=Storage.open(path,false); check(ro,"open read-only"); check(ro.root.labels.length===1,"reopen");' +
    'check(throws(()=>ro.root={}) && throws(()=>ro.root.labels.clear()),"read only"); ro.close();');
end;

procedure CheckIndexes(const FileName: string);
var
  ctx: IJSContext;
begin
  ctx := NewContext(FileName);
  ctx.Eval('let db=Storage.open(path); db.root=[]; let root=db.root;' +
    'for (const [t,k] of [["long",9007199254740993n],["float",1.25],["date",new Date(1999)]]) {' +
    'let i=db.createIndex(t); root.push(i); check(i.set(k,{t}),"typed insert");' +
    'check(i.get(k).t===t && i.type===t,"typed lookup");}' +
    'let many=db.createIndex("integer"); root.push(many);' +
    'for(let k=1200;k>=0;--k) many.set(k,{k});' +
    'check([...many.select(598,602,false,false,true)].map(x=>x.k).join()==="602,601,600,599","split range");' +
    'for(let k=0;k<801;k++) check(many.delete(k),"merge"); db.close();' +
    'let rd=Storage.open(path,false); check(Array.isArray(rd.root) && rd.root[3].length===400,"array root");' +
    'check(rd.root[3].get(1001).k===1001,"reopen split"); rd.close();');
end;

procedure LeaveInvalidEdit(const FileName: string);
var
  ctx: IJSContext;
begin
  ctx := NewContext(FileName);
  ctx.Eval('let db=Storage.open(path); db.root={count:8}; db.commit();' +
    'db.root.count=9; Object.defineProperty(db.root,"invalid",{enumerable:true,get(){throw Error("getter called")}});' +
    'check(throws(()=>db.commit()),"invalid field must fail commit");');
end;

procedure VerifyRollback(const FileName: string);
var
  ctx: IJSContext;
begin
  ctx := NewContext(FileName);
  ctx.Eval('let db=Storage.open(path,false); check(db.root.count===8 && !("invalid" in db.root),"rollback"); db.close();');
end;

procedure CheckDebuggerEditPersists(const FileName: string);
var
  ctx, reader: IJSContext;
  debugger: IJSDebugger;
  inspector: IJSDebuggerEx;
  stops, original, edited, resultValue: Integer;
begin
  ctx := NewContext(FileName);
  debugger := QuickJSFactory.NewDebugger(ctx);
  if not Supports(debugger, IJSDebuggerEx, inspector) then
    raise Exception.Create('Missing IJSDebuggerEx');
  stops := 0;
  original := -1;
  edited := -1;
  inspector.OnStop :=
    procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      Inc(stops);
      original := Sender.EvaluateInFrame(Stop.Id, 0, 'record.count').AsInteger;
      edited := Sender.EvaluateInFrame(Stop.Id, 0, 'record.count = 40').AsInteger;
    end;
  try
    debugger.Enable;
    resultValue := ctx.Eval('function edit(){const db=Storage.open(path);' +
      'const record=db.root; debugger; const result=record.count+=2;' +
      'db.commit(); db.close(); return result;} edit();', 'storage-debugger.js').AsInteger;
  finally
    inspector.OnStop := nil;
  end;
  if (stops <> 1) or (original <> 8) or (edited <> 40) or (resultValue <> 42) then
    raise Exception.CreateFmt('Debugger edit: stops=%d, before=%d, edited=%d, resumed=%d',
      [stops, original, edited, resultValue]);
  reader := NewContext(FileName);
  reader.Eval('const db=Storage.open(path,false);' +
    'check(db.root.count===42,"debugger edit persisted"); db.close();');
end;

procedure RunWorker;
var
  path: string;
begin
  path := TPath.GetTempFileName;
  try
    WriteDatabase(path);
    ReadDatabase(path);
    CheckIndexes(path);
    LeaveInvalidEdit(path);
    VerifyRollback(path);
    CheckDebuggerEditPersists(path);
  finally
    if TFile.Exists(path) then TFile.Delete(path);
    if TFile.Exists(path + '.other') then TFile.Delete(path + '.other');
  end;
end;

procedure ConcurrentCheck;
var
  workers: array[0..3] of TThread;
  gate: TEvent;
  i: Integer;
begin
  FillChar(workers, SizeOf(workers), 0);
  gate := TEvent.Create(nil, True, False, '');
  try
    for i := Low(workers) to High(workers) do
    begin
      workers[i] := TThread.CreateAnonymousThread(
        procedure
        begin
          if gate.WaitFor(10000) <> wrSignaled then raise Exception.Create('Start timeout');
          RunWorker;
        end);
      workers[i].FreeOnTerminate := False;
      workers[i].Start;
    end;
    gate.SetEvent;
    for i := Low(workers) to High(workers) do
    begin
      if not WaitForTestThread(workers[i], 30000) then
        raise Exception.Create('Storage worker timeout');
      if workers[i].FatalException <> nil then
        raise Exception.Create(Exception(workers[i].FatalException).Message);
    end;
  finally
    gate.SetEvent;
    for i := Low(workers) to High(workers) do workers[i].Free;
    gate.Free;
  end;
end;

procedure ReadLegacy(const FileName: string);
var
  ctx: IJSContext;
begin
  ctx := NewContext(FileName);
  ctx.Eval('let db=Storage.open(path,false); check(db,"legacy open"); let r=db.root;' +
    'check(r.person.name==="Ada" && r.person.score===73,"legacy fields");' +
    'check(r.items[0]===r.person && r.index.get(7)===r.person,"legacy identity and index"); db.close();');
end;

begin
  try
    if (ParamCount = 2) and (ParamStr(1) = '--legacy') then ReadLegacy(ParamStr(2))
    else ConcurrentCheck;
    Writeln('STORAGE CHECK PASSED');
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ' ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
