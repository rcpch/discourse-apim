export default <template>
  <div class="apim-figure" ...attributes>
    <dt>{{@label}}</dt>
    <dd>
      <span class="apim-figure__value">{{@value}}</span>
      {{#if @note}}
        <span class="apim-figure__note">{{@note}}</span>
      {{/if}}
    </dd>
  </div>
</template>
