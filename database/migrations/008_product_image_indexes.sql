-- Product image lookup order used by customer and restaurant menu APIs.
CREATE INDEX IF NOT EXISTS idx_product_images_product_sort
  ON product_images(product_id, sort_order);
