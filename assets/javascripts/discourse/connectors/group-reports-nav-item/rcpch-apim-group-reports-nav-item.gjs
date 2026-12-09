import { LinkTo } from "@ember/routing";

// .gjs connectors don't get the outlet's automatic <li> wrapper, so add our own
<template>
  <li class="group-reports-nav-item-outlet apim">
    <LinkTo @route="group.apim">
      API keys
    </LinkTo>
  </li>
</template>
