import { existsSync, readFileSync, writeFileSync } from 'node:fs';
const local = path => new URL(path, import.meta.url);
const data = JSON.parse(readFileSync(local('../streamscope.json'), 'utf8'));
if(existsSync(local('../streamscope-deep.json'))) data.deep=JSON.parse(readFileSync(local('../streamscope-deep.json'),'utf8'));
if(existsSync(local('../streamscope-words.json'))) data.deep=JSON.parse(readFileSync(local('../streamscope-words.json'),'utf8'));
const encoded = JSON.stringify(data).replaceAll('<','\\u003c');
const template = readFileSync(local('scope-template.html'),'utf8');
writeFileSync(local('../index.html'),template.replace('/*DATA*/null',()=>encoded));
