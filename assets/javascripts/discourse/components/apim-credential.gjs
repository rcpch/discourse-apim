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
      {{#if @credential.enabled}}
        <div class="credential-usage-this-year">
          {{#if @credential.usageThisYear}}
            <strong>{{@credential.usageThisYear.count}}</strong>
            calls since {{@credential.usageYearStart}}
            <span class="credential-usage-this-year-note">(resets on {{@credential.usageYearEnd}})</span>
          {{else}}
            <button
              {{on "click" @showUsageThisYear}}
              class="btn"
              disabled={{@credential.loadingUsageThisYear}}
            >
              {{#if @credential.loadingUsageThisYear}}
                Loading usage…
              {{else}}
                Show usage this year
              {{/if}}
            </button>
            {{#if @credential.usageThisYearFailed}}
              <span class="credential-usage-this-year-note">Usage is unavailable right now, please try again later</span>
            {{/if}}
          {{/if}}
        </div>
      {{/if}}
    </div>
  </div>
</template>
