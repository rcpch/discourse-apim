import { on } from "@ember/modifier";

<template>
  <div class="apim-credential">
    <div class="credential-header">
      <div class="credential-title">
        {{@credential.displayName}}
      </div>
    </div>
    <div class="credential-action">
      {{#if @credential.apiKey}}
        <code>{{@credential.apiKey}}</code>
      {{else if @credential.enabled}}
        <button {{on "click" @showApiKey}} class="btn">Show API key</button>
      {{else}}
        <button {{on "click" @createApiKey}} class="btn">Sign up</button>
      {{/if}}
    </div>
  </div>
</template>
