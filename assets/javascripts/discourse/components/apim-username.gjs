import { on } from "@ember/modifier";

<template>
  <div class="apim-username">
    <div class="credential-header">
      <div class="credential-title">Azure APIM user</div>
    </div>
    <div class="credential-action">
      <p class="apim-username-note">
        API credentials for this group are managed under this user in Azure
        APIM. Change it to adopt an existing APIM user, for example one created
        by hand in the Azure portal.
      </p>
      <div class="apim-username-controls">
        <input
          type="text"
          value={{@username.value}}
          disabled={{@username.saving}}
          {{on "input" @username.updateValue}}
        />
        <button {{on "click" @save}} class="btn" disabled={{@username.saving}}>
          {{#if @username.saving}}Saving…{{else}}Save{{/if}}
        </button>
      </div>
      {{#if @username.failed}}
        <p class="apim-username-note apim-username-error">
          Couldn't save that username. Check it matches the user ID in Azure
          and contains only letters, numbers, dots, dashes or @.
        </p>
      {{/if}}
    </div>
  </div>
</template>
