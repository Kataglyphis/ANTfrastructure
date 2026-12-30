// The browser gate's model, over [1, 3, 4, 4]: r + 2g + 3b per pixel, as web-engines-check.js expects.
func.func @main(%x: tensor<1x3x4x4xf32>) -> tensor<1x1x4x4xf32> {
  %weights = arith.constant dense<[[[[1.0]], [[2.0]], [[3.0]]]]> : tensor<1x3x1x1xf32>
  %zero = arith.constant 0.0 : f32
  %empty = tensor.empty() : tensor<1x1x4x4xf32>
  %start = linalg.fill ins(%zero : f32) outs(%empty : tensor<1x1x4x4xf32>) -> tensor<1x1x4x4xf32>
  %y = linalg.conv_2d_nchw_fchw {dilations = dense<1> : tensor<2xi64>, strides = dense<1> : tensor<2xi64>}
    ins(%x, %weights : tensor<1x3x4x4xf32>, tensor<1x3x1x1xf32>) outs(%start : tensor<1x1x4x4xf32>) -> tensor<1x1x4x4xf32>
  return %y : tensor<1x1x4x4xf32>
}
