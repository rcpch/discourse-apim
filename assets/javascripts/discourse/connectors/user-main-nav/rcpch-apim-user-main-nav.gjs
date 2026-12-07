import { LinkTo } from "@ember/routing";
import icon from "discourse/ui-kit/helpers/d-icon";

// .gjs connectors don't get the outlet's automatic <li> wrapper, so add our own
<template>
  <li class="user-main-nav-outlet apim">
    <LinkTo @route="user.apim">
      {{icon "server"}}
      <span>API keys</span>
    </LinkTo>
  </li>
</template>
