'use strict';

exports.activate=async context=>{
  const vscode=require('vscode');
  const {register}=await import('./controller.mjs');
  register(vscode,context);
};
