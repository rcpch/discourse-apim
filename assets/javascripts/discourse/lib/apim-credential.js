import { tracked } from '@glimmer/tracking';

export class ApimCredential {
  @tracked apiKey;

  constructor({ product, displayName, enabled }) {
    this.product = product;
    this.displayName = displayName;
    this.enabled = enabled;
  }
}
