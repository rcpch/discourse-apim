import { tracked } from '@glimmer/tracking';

const formatDate = (iso) =>
  new Date(iso).toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric' });

export class ApimCredential {
  @tracked apiKey;
  @tracked usageThisYear;
  @tracked loadingUsageThisYear = false;
  @tracked usageThisYearFailed = false;

  constructor({ product, displayName, enabled }) {
    this.product = product;
    this.displayName = displayName;
    this.enabled = enabled;
  }

  // The usage year runs from the anniversary of the subscription being created
  get usageYearStart() {
    return this.usageThisYear && formatDate(this.usageThisYear.periodStart);
  }

  get usageYearEnd() {
    return this.usageThisYear && formatDate(this.usageThisYear.periodEnd);
  }
}
