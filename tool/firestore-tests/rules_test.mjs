import fs from 'node:fs';
import assert from 'node:assert/strict';
import {createMockUserToken} from '@firebase/util';
import {initializeTestEnvironment, assertFails, assertSucceeds} from '@firebase/rules-unit-testing';
import {doc, collection, getDoc, getDocs, setDoc, updateDoc, deleteDoc} from 'firebase/firestore';
const env=await initializeTestEnvironment({
  projectId:'demo-sitrkey',
  firestore:{rules:fs.readFileSync(new URL('../../firestore.rules', import.meta.url),'utf8')}
});
let checks=0;
const pass=async p=>{await assertSucceeds(p);checks++;};
const fail=async p=>{await assertFails(p);checks++;};
const data={schema:1,revision:1,vaultId:'abcdefghijklmnopqrstuvwx',envelope:'synthetic-ciphertext-only'};
try {
  const alice=env.authenticatedContext('alice',{email_verified:true}).firestore();
  const bob=env.authenticatedContext('bob',{email_verified:true}).firestore();
  const unverified=env.authenticatedContext('alice',{email_verified:false}).firestore();
  const anon=env.unauthenticatedContext().firestore();
  const ref=db=>doc(db,'sitrkeyVaults','alice');
  await fail(getDoc(ref(anon)));
  await fail(setDoc(ref(anon),data));
  await fail(setDoc(ref(bob),data));
  await fail(setDoc(ref(unverified),data));
  await fail(setDoc(ref(alice),{...data, revision:2}));
  await fail(setDoc(ref(alice),{...data, plaintext:'synthetic'}));
  await fail(setDoc(ref(alice),{...data, envelope:''}));
  await fail(setDoc(ref(alice),{...data, envelope:'x'.repeat(750001)}));
  await pass(setDoc(ref(alice),data));
  await pass(getDoc(ref(alice)));
  await fail(getDoc(ref(bob)));
  await fail(getDoc(ref(unverified)));
  await fail(getDocs(collection(alice,'sitrkeyVaults')));
  await fail(updateDoc(ref(alice),{envelope:'second',revision:1}));
  await fail(updateDoc(ref(alice),{envelope:'second',revision:3}));
  await fail(updateDoc(ref(alice),{envelope:'second',revision:2,vaultId:'zyxwvutsrqponmlkjihgfedc'}));
  await pass(updateDoc(ref(alice),{envelope:'second',revision:2}));
  assert.equal((await getDoc(ref(alice))).data().revision,2); checks++;
  await fail(updateDoc(ref(bob),{envelope:'third',revision:3}));
  await fail(deleteDoc(ref(alice)));
  await fail(setDoc(doc(alice,'unrelated','data'),{x:1}));
  const block=db=>doc(db,'sitrkeyDeletionBlocks','alice');
  await fail(setDoc(block(alice),{blocked:true}));
  await env.withSecurityRulesDisabled(async ctx=>setDoc(block(ctx.firestore()),{blocked:true}));
  await fail(getDoc(block(alice)));
  await fail(deleteDoc(block(alice)));
  await fail(getDoc(ref(alice)));
  await fail(updateDoc(ref(alice),{envelope:'blocked',revision:3}));
  await env.withSecurityRulesDisabled(async ctx=>deleteDoc(ref(ctx.firestore())));
  await fail(setDoc(ref(alice),data));
  await pass(setDoc(doc(bob,'sitrkeyVaults','bob'),data));
  // Same REST fields and conditional writes as the Android transport.
  // Local demo emulator only: never use mock tokens against production.
  const url='http://127.0.0.1:8087/v1/projects/demo-sitrkey/databases/(default)/documents/sitrkeyVaults/rest-user';
  const token=createMockUserToken({sub:'rest-user',email_verified:true,iat:Math.floor(Date.now()/1000)},'demo-sitrkey');
  const commitUrl='http://127.0.0.1:8087/v1/projects/demo-sitrkey/databases/(default)/documents:commit';
  const body=(revision,envelope,currentDocument)=>JSON.stringify({writes:[{update:{name:'projects/demo-sitrkey/databases/(default)/documents/sitrkeyVaults/rest-user',fields:{schema:{integerValue:'1'},revision:{integerValue:String(revision)},vaultId:{stringValue:data.vaultId},envelope:{stringValue:envelope}}},currentDocument}]});
  const commit=(revision,envelope,currentDocument)=>fetch(commitUrl,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:body(revision,envelope,currentDocument)});
  const created=await commit(1,'ciphertext-v1',{exists:false});
  assert.equal(created.status,200);checks++;
  const creation=(await created.json()).writeResults[0];
  assert.ok(creation.updateTime);checks++;
  const createdAgain=await commit(1,'should-not-win',{exists:false});
  assert.notEqual(createdAgain.status,200);checks++;
  const second=await commit(2,'ciphertext-v2',{updateTime:creation.updateTime});
  assert.equal(second.status,200);checks++;
  const stale=await commit(3,'stale-should-not-win',{updateTime:creation.updateTime});
  assert.notEqual(stale.status,200);checks++;
  const fetched=await fetch(url,{headers:{Authorization:'Bearer '+token}});
  assert.equal(fetched.status,200);checks++;
  assert.equal((await fetched.json()).fields.envelope.stringValue,'ciphertext-v2');checks++;
  console.log('Firestore rule and REST checks: '+checks+' passed');
} finally {
  await env.cleanup();
}
