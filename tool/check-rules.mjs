import {gzipSync} from 'node:zlib';
import {createHash} from 'node:crypto';
// Only runs against the local demo Firestore emulator.
import assert from 'node:assert/strict';
const project='demo-vi-du';
const root='projects/'+project+'/databases/(default)/documents';
const api='http://127.0.0.1:18773/v1/';
const encode=obj=>Buffer.from(JSON.stringify(obj)).toString('base64url');
function auth(uid,provider='google.com'){
 const now=Math.floor(Date.now()/1000);
 return 'Bearer '+encode({alg:'none',typ:'JWT'})+'.'+encode({iss:'https://securetoken.google.com/'+project,aud:project,iat:now,exp:now+3600,auth_time:now,user_id:uid,sub:uid,firebase:{sign_in_provider:provider}})+'.';
}
const name=root+'/users/alice/wallet/current';
const headers=(uid,provider)=>uid?{Authorization:auth(uid,provider)}:{};
async function write(uid,doc=name,hash='a'.repeat(64),provider){
 const res=await fetch(api+root+':commit',{method:'POST',headers:{...headers(uid,provider),'Content-Type':'application/json'},body:JSON.stringify({writes:[{update:{name:doc,fields:{body:{bytesValue:'YWJj'},hash:{stringValue:hash},schema:{integerValue:'2'}}},updateTransforms:[{fieldPath:'updatedAt',setToServerValue:'REQUEST_TIME'}]}]})});
 if(![200,403].includes(res.status))console.log(await res.text());
 return res.status;
}
assert.equal(await write('alice'),200);
assert.equal(await write('alice',name.replace('current','backup')),200);
assert.equal(await write('bob'),403);
assert.equal(await write('alice',name,'bad'),403);
assert.equal(await write('alice',name,'a'.repeat(64),'password'),403);
assert.equal(await write('alice',name+'x'),403);
for (const [uid,expected] of [['alice',200],['bob',403],[null,403]]){
 assert.equal((await fetch(api+name,{headers:headers(uid)})).status,expected);
}
const original=await (await fetch(api+name,{headers:headers('alice')})).json();
const previous=await fetch(api+root+':commit',{method:'POST',headers:{...headers('alice'),'Content-Type':'application/json'},body:JSON.stringify({writes:[{update:{name:name.replace('current','previous'),fields:original.fields}}]})});
assert.equal(previous.status,200);
assert.equal((await fetch(api+name,{method:'DELETE',headers:headers('alice')})).status,403);
assert.equal((await fetch(api+root+'/users/alice/wallet',{headers:headers('alice')})).status,403);
console.log('12 Firestore emulator checks passed');


const head=name.replace('current','head');
const epoch='Abcdefghijklmnopqr12';
function op(name,fields){
 return {update:{name,fields},updateTransforms:[{fieldPath:'updatedAt',setToServerValue:'REQUEST_TIME'}]};
}
async function commit(uid,writes){
 const r=await fetch(api+root+':commit',{method:'POST',headers:{...headers(uid),'Content-Type':'application/json'},body:JSON.stringify({writes})});
 return r.status;
}
const meta=r=>op(head,{epoch:{stringValue:epoch},revision:{integerValue:String(r)},tag:{stringValue:epoch+'_'+r}});
const patch=r=>op(head+'/log/'+epoch+'_'+r,{tag:{stringValue:epoch+'_'+r},seq:{integerValue:'20'},device:{stringValue:'42'},body:{bytesValue:'YWJj'},hash:{stringValue:'a'.repeat(64)}});
const {updatedAt,...base}=original.fields;
assert.equal(await commit('alice',[op(name,base),meta(0)]),200);
assert.equal(await commit('alice',[meta(1)]),403);
assert.equal(await commit('bob',[patch(1),meta(1)]),403);
assert.equal(await commit('alice',[patch(1),meta(1)]),200);
assert.equal(await commit('alice',[patch(1),meta(1)]),403);
assert.equal(await commit('alice',[patch(3),meta(3)]),403);
assert.equal(await write('alice'),403);
assert.equal((await fetch(api+head+'/log/'+epoch+'_1',{headers:headers('bob')})).status,403);
assert.equal((await fetch(api+head+'/log/'+epoch+'_1',{headers:headers('alice')})).status,200);
console.log('9 incremental rules checks passed');


const send=async (operation,data)=>{
 const res=await fetch(api+root+':'+operation,{method:'POST',headers:{...headers('alice'),'Content-Type':'application/json'},body:JSON.stringify(data)});
 const json=await res.json();
 assert.equal(res.status,200,JSON.stringify(json.error));
 return json;
};
const batch=Array.from({length:20},(_,i)=>({table:'entries',id:i+1,deleted:false,data:{id:i+1,amount:-500,name:'Test',day:'2025-01-01',category:31,loan:null,period:null}}));
const body=gzipSync(JSON.stringify(batch));
const delta=patch(2);
delta.update.fields.body.bytesValue=body.toString('base64');
delta.update.fields.hash.stringValue=createHash('sha256').update(body).digest('hex');
const {transaction}=await send('beginTransaction',{});
const docs=await send('batchGet',{documents:[head],transaction});
assert.equal(docs[0].found.fields.revision.integerValue,'1');
const result=await send('commit',{writes:[delta,meta(2)],transaction});
assert.equal(result.writeResults.length,2);
console.log('Emulator: 20 rows, explicit document reads',docs.length,'committed writes',result.writeResults.length);
