#!/usr/bin/env python3
"""Validate the 147 json files produced by the ptrace/JNI harness."""
import json, os, collections, sys
BASE='/root/workspace/tingshu-apple/docs/research/moyu-jni-harness-plain'
ALL='/root/workspace/tingshu-apple/docs/research/moyu-jni-harness-plain-all.json'
files=sorted(f for f in os.listdir(BASE) if f.endswith('.json'))
print('files',len(files))
objs=[]
for i,f in enumerate(files):
    p=os.path.join(BASE,f)
    obj=json.load(open(p,encoding='utf8'))
    objs.append(obj)
assert len(files)==147
print('json_valid',len(objs),'list',sum(isinstance(x,list) for x in objs),'dict',sum(isinstance(x,dict) for x in objs))
allrows=json.load(open(ALL,encoding='utf8'))
print('all_rows',len(allrows))
print('endpoints',collections.Counter(r['url'].split('?')[0] for r in allrows).most_common())
print('sample_plugin_bytes',os.path.getsize(os.path.join(BASE,'0000.json')))
print('sample_check_bytes',os.path.getsize(os.path.join(BASE,'0003.json')))
print('ALL 147 JSON OK')

